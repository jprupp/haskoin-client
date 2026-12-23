{-# LANGUAGE GHC2024 #-}
{-# LANGUAGE OverloadedRecordDot #-}
{-# LANGUAGE OverloadedStrings #-}

-- | The JSON of this package against two files of recorded text, which no
-- change of the JSON library may alter. Their fields lie between tabs, and
-- @%@ with two hexadecimal digits is a byte in them.
--
-- @test\/data\/json-written.txt@ has a line for each value of
-- "Haskoin.Store.JsonCases": the name of its kind and its own name, the
-- bytes written for it, the result of reading them and, for an answer of the
-- API, its status and headers.
--
-- @test\/data\/json-read.txt@ has other documents. A line that does not
-- begin with a tab names a written value, to be read as its kind. Below it,
-- after a tab, is a piece of its bytes that is there once, or nothing for
-- all of them; and below that, after two tabs, are the documents: the text
-- that takes the place of the piece, and the result.
--
-- The results are:
--
-- * @refused@;
-- * @kept@: the value read is written as this very document;
-- * @same@: it is the value as it was before the piece was replaced;
-- * @=@ and a text: it is written with that text in the place of the piece;
-- * @:@ and a text: that is all that is written for it.
--
-- Each document is read whole and in pieces of one byte, with one result.
--
-- To make them again, after a change of the JSON that is meant:
--
-- 1. run this module in this folder with @RECORD_JSON=1@ in the environment:
--    it writes the first file;
-- 2. run @scripts\/json-documents.py@, which writes the documents of the
--    second file with @?@ for each result;
-- 3. run this module again with @RECORD_JSON=1@: it puts the results in the
--    place of each @?@. Read what changed in both files before you commit it.
--
-- A run that records fails, for it compares nothing; without the variable no
-- file is written.
module Haskoin.Store.JsonRecordSpec (spec) where

import Control.Monad (forM_, when)
import Data.ByteString (ByteString)
import Data.ByteString qualified as B
import Data.ByteString.Char8 qualified as C
import Data.ByteString.Lazy qualified as L
import Data.HashMap.Strict qualified as HashMap
import Data.List (mapAccumL, sort)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust)
import Data.Text qualified as T
import Data.Text.Encoding (decodeLatin1, encodeUtf8)
import Haskoin (Net (..), Satoshi (..))
import Haskoin.Network.Bloom (maxBloomSize, maxFilterAddSize)
import Haskoin.Store.Api.Binfo (getBinfoBalance)
import Haskoin.Store.Data (BinfoShortBal (..), EventCommand)
import Haskoin.Store.JsonCases
import Haskoin.Util (decodeHex, encodeHex)
import System.Environment (lookupEnv)
import Test.Hspec

writtenFile, documentsFile :: FilePath
writtenFile = "test/data/json-written.txt"
documentsFile = "test/data/json-read.txt"

-- | A document, with its fields as the file has them.
data Document = Document
  { base :: !ByteString,
    piece :: !ByteString,
    text :: !ByteString,
    result :: !ByteString
  }
  deriving (Eq, Show)

spec :: Spec
spec = describe "Recorded JSON" $ do
  recording <- runIO (isJust <$> lookupEnv "RECORD_JSON")
  when recording . runIO $ C.writeFile writtenFile $! C.unlines (map (fields . snd) nowWritten)
  written <- runIO (map (C.split '\t') . C.lines <$> C.readFile writtenFile)
  documents <- runIO (readDocuments <$> C.readFile documentsFile)
  let bytes = Map.fromList [(name, unescaped value) | name : value : _ <- written]
      lineOf = Map.fromList [(name, fields l) | l@(name : _) <- written]
      filled = [if d.result == "?" then d {result = reading bytes d} else d | d <- documents]
  when recording . runIO $ C.writeFile documentsFile $! showDocuments filled

  it "is all there" $ do
    when recording $ expectationFailure "this run recorded the JSON, and compared nothing"
    sameTexts [("the names", names written, names (map snd nowWritten))]

  describe "is written as recorded, and read back" $
    forM_ kinds $ \(Kind kind _ _) ->
      it kind $
        sameTexts [(name, at name lineOf, fields l) | (k, l@(name : _)) <- nowWritten, k == kind]

  describe "is read as recorded" $
    forM_ kinds $ \(Kind kind _ _) ->
      it kind $ do
        let mine = [d | d <- documents, kindOf d.base == C.pack kind]
        when (null mine) $ expectationFailure "no document is recorded"
        sameTexts [(fields [d.base, d.piece, d.text], d.result, reading bytes d) | d <- mine]

  it "has the balances of Blockchain.info in the order of their map" $ do
    let balance n = BinfoShortBal (Satoshi n) n (Satoshi n)
        balances = HashMap.fromList [(T.pack ("address" <> show n), balance n) | n <- [1 .. 50]]
        members = [("\"" <> encodeUtf8 a <> "\":") <> L.toStrict (plain.encoded b) | (a, b) <- HashMap.toList balances]
    -- else a writer that sorts them would pass
    HashMap.keys balances `shouldNotBe` sort (HashMap.keys balances)
    sameTexts
      [ ( "the balances",
          "{" <> C.intercalate "," members <> "}",
          L.toStrict ((answer (getBinfoBalance @Btc)).encoded balances)
        )
      ]

  it "has a Bloom filter and an element for one up to their greatest sizes" $ do
    let taken text = isJust ((plain @(EventCommand Btc)).decoded (L.fromStrict text))
        zeros size = "\"" <> C.replicate (2 * size) '0' <> "\""
        load size = "{\"type\":\"filterload\",\"filter\":" <> zeros size <> ",\"functions\":1,\"tweak\":0,\"flags\":0}"
        add size = "{\"type\":\"filteradd\",\"data\":" <> zeros size <> "}"
    map (taken . load) [maxBloomSize, maxBloomSize + 1] `shouldBe` [True, False]
    map (taken . add) [maxFilterAddSize, maxFilterAddSize + 1] `shouldBe` [True, False]
  where
    fields = C.intercalate "\t"
    names = C.unwords . concatMap (take 1)

-- | Fails with the number of texts that are not as recorded, the name of the
-- first one and the place where it differs. hspec would compare whole texts,
-- which takes gigabytes for long ones.
sameTexts :: [(ByteString, ByteString, ByteString)] -> Expectation
sameTexts texts = case [t | t@(_, recorded, now) <- texts, recorded /= now] of
  [] -> return ()
  differing@((name, recorded, now) : _) ->
    let place = length (takeWhile id (B.zipWith (==) recorded now))
        excerpt = show . B.take 100 . B.drop (place - 30)
     in expectationFailure . unlines $
          [ show (length differing) <> " of " <> show (length texts) <> " differ, first " <> show (B.take 300 name),
            "from byte " <> show place <> " on",
            "recorded: " <> excerpt recorded,
            "now:      " <> excerpt now
          ]

kindOf :: ByteString -> ByteString
kindOf = C.takeWhile (/= '/')

-- | Every value as the code writes it now, and reads it back: its kind and
-- the fields of its line.
nowWritten :: [(String, [ByteString])]
nowWritten =
  [ (kind, [C.pack (kind <> "/" <> name), escaped value, outcome form value value] <> maybe [] pure (form.beside x))
  | Kind kind form values <- kinds,
    (name, x) <- values,
    let value = L.toStrict (form.encoded x)
  ]

-- | What reading a document gives, beside the value that it was made from.
outcome :: Form a -> ByteString -> ByteString -> ByteString
outcome form value whole
  | inPieces == atOnce = atOnce
  | otherwise = "in pieces " <> inPieces <> ", at once " <> atOnce
  where
    atOnce = result (L.fromStrict whole)
    inPieces = result (L.fromChunks (map B.singleton (B.unpack whole)))
    result document = case L.toStrict . form.encoded <$> form.decoded document of
      Nothing -> "refused"
      Just out
        | out == whole -> "kept"
        | out == value -> "same"
        | otherwise -> ": " <> escaped out

-- | How each kind reads a document.
readers :: Map ByteString (ByteString -> ByteString -> ByteString)
readers = Map.fromList [(C.pack kind, outcome form) | Kind kind form _ <- kinds]

-- | The result of a document, as the file has it.
reading :: Map ByteString ByteString -> Document -> ByteString
reading written d
  | B.null old = result (unescaped d.text)
  | B.null rest || old `B.isInfixOf` B.drop 1 rest = error ("a piece that is not there once: " <> show d)
  | otherwise =
      let full = result (front <> unescaped d.text <> back)
       in case B.stripPrefix (": " <> escaped front) full >>= B.stripSuffix (escaped back) of
            Just middle -> "= " <> middle
            Nothing -> full
  where
    value = at d.base written
    result = at (kindOf d.base) readers value
    old = unescaped d.piece
    (front, rest) = B.breakSubstring old value
    back = B.drop (B.length old) rest

at :: ByteString -> Map ByteString a -> a
at k = Map.findWithDefault (error ("not recorded: " <> show k)) k

readDocuments :: ByteString -> [Document]
readDocuments = concat . snd . mapAccumL next ("", "") . C.lines
  where
    next (base, piece) l = case C.split '\t' l of
      ["", "", text, result] -> ((base, piece), [Document {base, piece, text, result}])
      ["", piece'] -> ((base, piece'), [])
      [base'] -> ((base', ""), [])
      _ -> error ("not a document: " <> show l)

showDocuments :: [Document] -> ByteString
showDocuments ds = C.unlines (concat (zipWith line (Nothing : map Just ds) ds))
  where
    line previous d =
      [d.base | fmap (.base) previous /= Just d.base]
        <> ["\t" <> d.piece | fmap place previous /= Just (place d)]
        <> ["\t\t" <> d.text <> "\t" <> d.result]
    place d = (d.base, d.piece)

-- | Bytes with those of control characters and @%@ written as @%@ and two
-- hexadecimal digits.
escaped :: ByteString -> ByteString
escaped = B.concatMap $ \w ->
  if w < 0x20 || w == 0x7f || w == 0x25 then "%" <> encodeUtf8 (encodeHex (B.singleton w)) else B.singleton w

unescaped :: ByteString -> ByteString
unescaped t = case C.break (== '%') t of
  (front, rest)
    | B.null rest -> front
    | Just byte <- decodeHex (decodeLatin1 (B.take 2 (B.drop 1 rest))) ->
        front <> byte <> unescaped (B.drop 3 rest)
    | otherwise -> error ("not a byte: " <> show rest)
