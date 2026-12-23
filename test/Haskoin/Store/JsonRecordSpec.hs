{-# LANGUAGE GHC2024 #-}
{-# LANGUAGE OverloadedRecordDot #-}
{-# LANGUAGE OverloadedStrings #-}

-- | The JSON of this package against two files of recorded text, which no
-- change of the JSON library may alter. Their fields lie between tabs, and
-- @%@ with two hexadecimal digits is a byte in them.
--
-- @test\/data\/json-written.txt@ has a line for each value of
-- "Haskoin.Store.JsonCases": the name of its kind and its own name, the
-- bytes written for it, and the result of reading them.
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
-- To make them again, after a change of the JSON that is meant:
--
-- 1. remove @test\/data\/json-written.txt@, empty @test\/data\/json-read.txt@
--    and run this module in this folder: it writes the first file;
-- 2. run @scripts\/json-documents.py@, which writes the documents of the
--    second file with @?@ for each result;
-- 3. run this module again: it puts the results in the place of each @?@.
--    Read what changed in both files before you commit it.
--
-- A file that is written here fails the run that writes it. @haskell-dev@
-- lists the tests before it runs them, and that writes the file already.
module Haskoin.Store.JsonRecordSpec (spec) where

import Control.Monad (forM_, unless, when)
import Data.ByteString (ByteString)
import Data.ByteString qualified as B
import Data.ByteString.Char8 qualified as C
import Data.ByteString.Lazy qualified as L
import Data.List (mapAccumL)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Text.Encoding (decodeLatin1, encodeUtf8)
import Haskoin.Store.JsonCases
import Haskoin.Util (decodeHex, encodeHex)
import System.Directory (doesFileExist)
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
  there <- runIO (doesFileExist writtenFile)
  unless there . runIO $ C.writeFile writtenFile $! C.unlines (map (fields . snd) nowWritten)
  written <- runIO (map (C.split '\t') . C.lines <$> C.readFile writtenFile)
  documents <- runIO (readDocuments <$> C.readFile documentsFile)
  let bytes = Map.fromList [(name, unescaped value) | name : value : _ <- written]
      open = filter ((== "?") . (.result)) documents
      filled = [if d.result == "?" then d {result = reading bytes d} else d | d <- documents]
  unless (null open) . runIO $ C.writeFile documentsFile $! showDocuments filled

  it "is all there" $ do
    unless there $ expectationFailure (writtenFile <> " was not there, and is now recorded")
    unless (null open) $
      expectationFailure (documentsFile <> " had " <> show (length open) <> " results to fill in")
    concatMap (take 1) written `shouldBe` concatMap (take 1 . snd) nowWritten

  describe "is written as recorded, and read back" $
    forM_ kinds $ \(Kind kind _ _) ->
      it kind $
        [l | l@(name : _) <- written, kindOf name == C.pack kind]
          `shouldBe` [l | (k, l) <- nowWritten, k == kind]

  describe "is read as recorded" $
    forM_ kinds $ \(Kind kind _ _) ->
      it kind $ do
        let mine = [d | d <- documents, kindOf d.base == C.pack kind]
        when (null mine) $ expectationFailure "no document is recorded"
        forM_ mine $ \d -> d {result = reading bytes d} `shouldBe` d
  where
    fields = C.intercalate "\t"

kindOf :: ByteString -> ByteString
kindOf = C.takeWhile (/= '/')

-- | Every value as the code writes it now, and reads it back: its kind and
-- the fields of its line.
nowWritten :: [(String, [ByteString])]
nowWritten =
  [ (kind, [C.pack (kind <> "/" <> name), escaped value, outcome form value value])
  | Kind kind form values <- kinds,
    (name, x) <- values,
    let value = L.toStrict (form.encoded x)
  ]

-- | What reading a document gives, beside the value that it was made from.
outcome :: Form a -> ByteString -> ByteString -> ByteString
outcome form value whole = case L.toStrict . form.encoded <$> form.decoded (L.fromStrict whole) of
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
  (plain, rest)
    | B.null rest -> plain
    | Just byte <- decodeHex (decodeLatin1 (B.take 2 (B.drop 1 rest))) ->
        plain <> byte <> unescaped (B.drop 3 rest)
    | otherwise -> error ("not a byte: " <> show rest)
