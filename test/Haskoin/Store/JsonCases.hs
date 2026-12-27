{-# LANGUAGE GHC2024 #-}
{-# LANGUAGE DataKinds #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE OverloadedRecordDot #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE NoFieldSelectors #-}

-- | Fixed values of every type whose JSON leaves this package, for
-- "Haskoin.Store.JsonRecordSpec", which holds the bytes recorded for each.
--
-- 'bytesOf' and 'treeOf' are the only calls into the JSON library: the
-- forms below are made of them, of the codecs of warpy and of the
-- instances. The first value of a kind is a small one: the documents that
-- are read are made from it.
module Haskoin.Store.JsonCases
  ( Form (..),
    Kind (..),
    kinds,
    plain,
    answer,
  )
where

import Chains
import Control.Monad ((>=>))
import Data.ByteString (ByteString)
import Data.ByteString qualified as B
import Data.ByteString.Builder qualified as BB
import Data.ByteString.Char8 qualified as C
import Data.ByteString.Lazy qualified as L
import Data.Bytewise.Json (Encoding, FromJSON, ToJSON, Value, parseJSON, parseMaybe, toEncoding)
import Data.Bytewise.Json qualified as A
import Data.Bytewise.Json qualified as E
import Data.HashMap.Strict qualified as HashMap
import Data.List (intersperse)
import Data.Maybe (fromJust)
import Data.Sequence qualified as Seq
import Data.Text (Text)
import Data.Text qualified as T
import Data.Word (Word64)
import Haskoin
import Haskoin.Store.Api.Binfo
import Haskoin.Store.Api.Blocks (getBlockHeightRaw, getBlockRaw)
import Haskoin.Store.Api.Errors (ApiError (..), storeErrors)
import Haskoin.Store.Api.Events (getEvents)
import Haskoin.Store.Api.Json
import Haskoin.Store.Api.Json.Binfo
import Haskoin.Store.Api.Mempool (getDsProof, getDsProofs)
import Haskoin.Store.Api.Params (exampleXPub)
import Haskoin.Store.Api.Transactions (Published (..), postTx)
import Haskoin.Store.Data
import Network.HTTP.Types
  ( ResponseHeaders,
    Status (..),
    status200,
    status400,
    status404,
    status405,
    status409,
    status413,
    status429,
    status500,
    status503,
  )
import Warpy.Endpoint (Endpoint (..))
import Warpy.Error (Errors (..), ParamError (..), Place (..), errorAnswer)
import Warpy.Json (Json, booleanJson, decodeJson, encodeJson, nullableJson)
import Warpy.Response (Outgoing (..), Response (..), bodyBytes)
import Warpy.Stream (Part (..), Stream (..), streamOf)
-- The fields of the records of the API have the names of these functions.
import Prelude hiding (head, last, max, min, sequence)

-- | The bytes of what an encoder writes.
bytesOf :: Encoding -> L.ByteString
bytesOf = E.encodingToLazyByteString

-- | A whole document as a tree, 'Nothing' if it is not JSON.
treeOf :: L.ByteString -> Maybe Value
treeOf = A.decode

-- | How the values of a type are written, and read if the document is
-- taken.
data Form a = Form
  { encoded :: a -> L.ByteString,
    decoded :: L.ByteString -> Maybe a,
    -- | the status and the headers of the answer, if it is one
    beside :: a -> Maybe ByteString
  }

-- | A name, a form and values, each with a name.
data Kind = forall a. Kind !String !(Form a) ![(String, a)]

-- | The form of the instances of a type.
plain :: (ToJSON a, FromJSON a) => Form a
plain = Form (bytesOf . toEncoding) (treeOf >=> parseMaybe parseJSON) (const Nothing)

-- | The form of a codec.
codec :: Json a -> Form a
codec j = Form (encodeJson j) (either (const Nothing) Just . decodeJson j) (const Nothing)

-- | The form that depends on a setting, such as that of the addresses.
marshalled :: (MarshalJSON s a) => s -> Form a
marshalled s = Form (bytesOf . marshalEncoding s) (treeOf >=> parseMaybe (unmarshalValue s)) (const Nothing)

-- | The form of the answer of an endpoint, whole.
answer :: Endpoint i o -> Form o
answer e =
  Form
    { encoded = \x -> maybe (error "an answer in pieces") id (bodyBytes (e.response.send x).body),
      decoded = e.response.receive status200 Nothing >=> either (const Nothing) Just,
      beside = \x -> let out = e.response.send x in Just (statusLine out.status out.headers)
    }

-- | The form of the answer of an error, its body read as that of a status.
errorOf :: Status -> Form ApiError
errorOf st =
  Form
    { encoded = \e -> let (_, _, body) = errorAnswer storeErrors e in bytesOf body,
      decoded = treeOf >=> storeErrors.decode st,
      beside = \e -> let (status, headers, _) = errorAnswer storeErrors e in Just (statusLine status headers)
    }

-- | A status and headers in one line.
statusLine :: Status -> ResponseHeaders -> ByteString
statusLine st headers =
  C.intercalate "; " $
    (C.pack (show st.statusCode) <> " " <> st.statusMessage)
      : [C.pack (show name) <> ": " <> value | (name, value) <- headers]

-- | The form of a list of unspent outputs that the store writes itself.
unspentRows :: (KnownNetwork n) => Form [Unspent n]
unspentRows =
  Form
    { encoded = \us -> BB.toLazyByteString ("[" <> mconcat (intersperse "," (unspentJsonList us)) <> "]"),
      decoded = plain.decoded,
      beside = const Nothing
    }

-- | The kinds that depend on the network are there for both chains, except
-- those that the second one adds nothing to.
kinds :: [Kind]
kinds = common <> binfoCommon <> filter new (concat (chains networkKinds <> chains binfoKinds))
  where
    new (Kind name _ _) = name `notElem` map (<> ".bch") ofBitcoin <> map (<> ".btc") ofBitcoinCash
    ofBitcoinCash =
      [ "BinfoBalance-legacy",
        "BinfoTx-legacy",
        "BinfoTxInput-legacy",
        "BinfoTxOutput-legacy"
      ]
    ofBitcoin =
      [ "SerialList-Transaction",
        "XPubUnspent",
        "RawBlocks",
        "RawBlock",
        "BinfoUnspent",
        "BinfoUnspents",
        "BinfoBlock",
        "BinfoBlock-head",
        "BinfoBlocks",
        "BinfoBlock-parts",
        "BinfoBlocks-parts",
        "BinfoTxInput",
        "BinfoXPubPath",
        "BinfoMempool"
      ]

-- | Text with all that JSON escapes, and characters of one to four bytes.
nasty :: Text
nasty = "q\"b\\s/t\tn\nr\rb\bf\fz\0e\ESCd\DEL c\x85 \xe9 \x7ff \x2028\xffff \x1f600 \x10ffff <&>'"

-- | Doubles that are written in different ways.
doubles :: [(String, Double)]
doubles =
  [ ("fraction", 57321.5),
    ("whole", 1),
    ("zero", 0),
    ("minus-zero", -0.0),
    ("negative", -0.25),
    ("small", 1.0e-9),
    ("tenth", 0.1),
    ("large", 1.0e21),
    ("big-whole", 123456789012),
    ("largest", 1.7976931348623157e308),
    ("smallest", 5.0e-324),
    ("nan", 0 / 0),
    ("infinity", 1 / 0),
    ("minus-infinity", -1 / 0)
  ]

txidA, txidB, txidZero, txidLast :: TxHash
txidA = "00112233445566778899aabbccddeeff0123456789abcdeffedcba9876543210"
txidB = "4a5e1e4baab89f3a32518a88c31bc87f618f76673e2cc77ab2127b7afdeda33b"
txidZero = "0000000000000000000000000000000000000000000000000000000000000000"
txidLast = "ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff"

blockA, blockB :: BlockHash
blockA = "000000000019d6689c085ae165831e934ff763ae46a2a6c172b3f1b60a8ce26f"
blockB = "00000000839a8e6886ab5951d76f411475428afc90947ee320161bbf18eb6048"

w64 :: Word64
w64 = maxBound

sat :: Word64 -> Satoshi
sat = Satoshi

-- | Kinds whose text is the same on every network.
common :: [Kind]
common =
  [ Kind "BlockRef" plain $
      [ ("block", BlockRef 840000 12),
        ("block-zero", BlockRef 0 0),
        ("block-last", BlockRef maxBound maxBound),
        ("mempool", MemRef 1713571767),
        ("mempool-zero", MemRef 0),
        ("mempool-last", MemRef w64)
      ],
    Kind "TxRef" plain [("block", TxRef (BlockRef 1 2) txidA), ("mempool", TxRef (MemRef w64) txidLast)],
    Kind "Spender" plain [("one", Spender txidA 1), ("last", Spender txidLast maxBound), ("zero", Spender txidZero 0)],
    Kind "TxId" plain [("one", TxId txidA)],
    Kind "XPubSummary" plain $
      [ ("one", XPubSummary (sat 1) (sat 2) (sat 3) 4 5 6),
        ("last", XPubSummary (sat w64) (sat w64) (sat w64) w64 maxBound maxBound)
      ],
    Kind "GenericResult-NullableBoolean" (codec (genericResultJson "R" (nullableJson booleanJson))) $
      [("true", GenericResult (Just True)), ("false", GenericResult (Just False)), ("null", GenericResult Nothing)],
    Kind
      "GenericResult-Text"
      (plain @(GenericResult Text))
      [ ("text", GenericResult "a"),
        ("nasty", GenericResult nasty)
      ],
    Kind "RawResult-Spender" (plain @(RawResult Spender)) [("one", RawResult (Spender txidA 1))],
    Kind "RawResult-Spender-codec" (codec (rawResultJson "R")) [("one", RawResult (Spender txidA 1))],
    Kind "RawResultList-Spender" (plain @(RawResultList Spender)) $
      [("two", RawResultList [Spender txidA 1, Spender txidB 2]), ("empty", RawResultList [])],
    Kind "RawResultList-Spender-codec" (codec (rawResultListJson "R")) $
      [("two", RawResultList [Spender txidA 1, Spender txidB 2]), ("empty", RawResultList [])],
    Kind "SerialHex-Spender" (codec (serialHexJson "R")) [("one", Spender txidA 1)],
    Kind "SerialList-BlockRef" (plain @(SerialList BlockRef)) $
      [ ("two", SerialList [BlockRef 1 2, MemRef 3]),
        ("empty", SerialList []),
        ("long", SerialList [BlockRef h (h * 7919) | h <- [1 .. 100]])
      ],
    Kind "SerialList-BlockRef-codec" (codec (serialListJson blockRefJson)) $
      [("two", SerialList [BlockRef 1 2, MemRef 3]), ("empty", SerialList [])],
    Kind "TxHash" (codec txHashJson) [("one", txidA), ("zero", txidZero), ("last", txidLast)],
    Kind "Event" plain [("block", EventBlock blockA), ("tx", EventTx txidA)],
    Kind "Except" plain excepts,
    Kind "Except-codec" (codec exceptJson) (take 2 excepts),
    Kind "ApiError-400" (errorOf status400) $
      [("bad", ApiExcept BadRequest)]
        <> [ (name, storeErrors.param e)
           | (name, e) <-
               [ ("missing", Missing InQuery "addresses"),
                 ("invalid-path", Invalid InPath "txid" "xyz" "not hex"),
                 ("invalid", Invalid InQuery "limit" ("-1 " <> nasty) "not a number"),
                 ("unknown", Unknown ["one", "tw\"o"] ["limit"]),
                 ("body-large", BodyTooLarge 1000),
                 ("body-bad", BadBody "why"),
                 ("worded", Worded "words of the endpoint" (BadBody "why"))
               ]
           ]
        <> [("string", ApiExcept (StringError "why")), ("key", ApiExcept (KeyExposure "why"))],
    Kind "ApiError-404" (errorOf status404) [("not-found", storeErrors.notFound)],
    Kind "ApiError-405" (errorOf status405) $
      [ ("two", storeErrors.methodNotAllowed ["GET", "HEAD"]),
        ("one", MethodNotAllowed ["POST"]),
        ("none", MethodNotAllowed []),
        ("nasty", MethodNotAllowed [nasty])
      ],
    Kind "ApiError-409" (errorOf status409) [("conflict", ApiExcept (TxIndexConflict [txidA, txidB]))],
    Kind "ApiError-413" (errorOf status413) [("too-large", ApiExcept RequestTooLarge)],
    Kind "ApiError-429" (errorOf status429) [("busy", ServerBusy (Just 7)), ("busy-unsaid", ServerBusy Nothing)],
    Kind "ApiError-500" (errorOf status500) $
      [("server", ApiExcept ServerError), ("timeout", ApiExcept ServerTimeout)],
    Kind "ApiError-503" (errorOf status503) $
      [("wallet", WalletFailed), ("behind", ApiExcept BehindFleet)],
    Kind "Published" (answer (postTx @'Btc)) $
      [ ("plain", Published {txid = txidA, message = Nothing, checked = False}),
        ("message", Published {txid = txidA, message = Just nasty, checked = False}),
        ("checked", Published {txid = txidA, message = Just "", checked = True})
      ],
    Kind "DsProofIds" (streamed (answer getDsProofs)) $
      [("two", ["ab", nasty]), ("empty", [])],
    Kind "DsProof" (answer getDsProof) $
      [ (name, fromJust (treeOf text))
      | (name, text) <-
          [ ( "small",
              "{\"dspid\":\"ab\",\"txid\":\"cd\",\
              \\"outpoint\":{\"txid\":\"ef\",\"vout\":1},\"spenders\":[{\"a\":1}]}"
            ),
            ("order", "{\"zz\":1,\"b\":{\"y\":[],\"a\":{}},\"a\":null,\"dspid\":true,\"\":\"\",\"B\":false}"),
            ("numbers", "[0,-0,1.0,1.50,1e3,1E-3,-2.5e+2,1e30,12345678901234567890123,0.1,1e1000,-1]"),
            ("strings", "[\"\\u00e9\\ud83d\\ude00\\/\\u0000\\u001f\\u007f\\\"\\\\\"]")
          ]
      ],
    Kind "Events-lines" (streamed (answer (getEvents @'Btc))) $
      [("two", [EventBlock blockA, EventTx txidA]), ("empty", [])]
  ]
    <> healthKinds
    <> databaseKinds

excepts :: [(String, Except)]
excepts =
  [ ("user", UserError "bad \"limit\""),
    ("not-found", ThingNotFound),
    ("server", ServerError),
    ("bad-request", BadRequest),
    ("user-empty", UserError ""),
    ("user-nasty", UserError (T.unpack nasty)),
    ("user-surrogate", UserError "\xd800"),
    ("string", StringError "why"),
    ("string-nasty", StringError (T.unpack nasty)),
    ("conflict", TxIndexConflict [txidA, txidB]),
    ("conflict-one", TxIndexConflict [txidA]),
    ("conflict-none", TxIndexConflict []),
    ("timeout", ServerTimeout),
    ("too-large", RequestTooLarge),
    ("behind", BehindFleet),
    ("key", KeyExposure "why"),
    ("key-nasty", KeyExposure (T.unpack nasty))
  ]

healthKinds :: [Kind]
healthKinds =
  [ Kind "Health" plain $
      [ ( "small",
          Health
            { text = "well",
              checks =
                [Check Passing "node" (FleetDetail (FleetHealth True False True False (Just "3f")))]
            }
        ),
        ("empty", Health {text = "", checks = []}),
        ("degraded", Health {text = nasty, checks = [Check st "t" d | st <- [Passing, Degraded], (_, d) <- details]}),
        ( "failing",
          Health
            { text = "down",
              checks =
                [Check st "t" d | (st, (_, d)) <- zip [Passing, Degraded, Failing] details]
            }
        )
      ],
    Kind "Check" plain $
      [ (name <> suffix, Check st "t" d)
      | (name, d) <- details,
        (suffix, st) <- [("", Passing), ("-degraded", Degraded), ("-failing", Failing)],
        st == Passing || name == "service"
      ],
    Kind "ServiceHealth" plain $
      [ ("one", ServiceHealth "3.0.0" "btc" 1713571767),
        ("epoch", ServiceHealth "" "" 0),
        ("leap", ServiceHealth nasty nasty 1709208000),
        ("far", ServiceHealth "3" "bch" 253402300799),
        ("five-digits", ServiceHealth "3" "bch" 253402300800),
        ("last", ServiceHealth "3" "bch" w64)
      ],
    Kind "PreparePhase" plain $
      [ ("starting", PrepareStarting),
        ("asking", PrepareAsking),
        ("node", PrepareWaitingForNode),
        ("download", PrepareWaitingForDownload),
        ("index", PrepareWaitingForIndex),
        ("bootstrap", PrepareBootstrap)
      ],
    Kind "PreparationHealth" plain $
      [ ("full", preparation),
        ("none", PreparationHealth PrepareAsking False False Nothing Nothing Nothing Nothing Nothing Nothing)
      ],
    Kind "NodeHealth" plain $
      [ ("following", node),
        ("stopped", node {synced = False, stop = Just nasty} :: NodeHealth),
        ("checking", NodeHealth False False True Nothing (Just (3, 288)) True),
        ("checking-ends", NodeHealth True False True (Just "") (Just (minBound, maxBound)) False)
      ],
    Kind "BlocksHealth" plain $
      [ ("one", blocks),
        ("unknown", BlocksHealth Nothing 0 0 minBound Nothing),
        ("ahead", BlocksHealth (Just 10) 12 3 (-5) (Just 0)),
        ("last", BlocksHealth (Just maxBound) 0 maxBound maxBound (Just w64))
      ],
    Kind "MempoolHealth" plain $
      [ ("one", mempool),
        ("ends", MempoolHealth False True False True 0 maxBound 0 maxBound minBound maxBound)
      ],
    Kind "FleetHealth" plain $
      [ ("one", FleetHealth True False True False (Just "3f")),
        ("other", FleetHealth False True False True Nothing)
      ],
    Kind "PriceService" plain $
      [ ("up", PriceUp 5),
        ("not-asked", PriceNotAsked),
        ("up-negative", PriceUp minBound),
        ("down", PriceDown (Just maxBound)),
        ("down-never", PriceDown Nothing)
      ],
    Kind
      "PriceHealth"
      plain
      [ ("one", PriceHealth (PriceUp 5) PriceNotAsked),
        ("down", PriceHealth (PriceDown Nothing) (PriceUp 0))
      ]
  ]
  where
    preparation =
      PreparationHealth
        PrepareBootstrap
        True
        False
        (Just 1)
        (Just 2)
        (Just maxBound)
        (Just "s")
        (Just nasty)
        (Just "r")
    node = NodeHealth True True True Nothing Nothing False
    blocks = BlocksHealth (Just 840001) 840000 2 600 (Just 7200)
    mempool = MempoolHealth True True False False 1 2 3 4 5 6
    details =
      [ ("service", ServiceDetail (ServiceHealth "3.0.0" "btc" 1713571767)),
        ("preparation", PreparationDetail preparation),
        ("node", NodeDetail node),
        ("blocks", BlocksDetail blocks),
        ("mempool", MempoolDetail mempool),
        ("fleet", FleetDetail (FleetHealth True False True False (Just "3f"))),
        ("prices", PricesDetail (PriceHealth (PriceUp 5) (PriceDown Nothing))),
        ("other", OtherDetail "new" (tree "{\"z\":[1,2.50,1e2,null],\"a\":{\"c\":\"x\",\"b\":true}}")),
        ("other-empty", OtherDetail "new" (tree "{}")),
        ("other-list", OtherDetail "new" (tree "[1]")),
        ("other-null", OtherDetail (T.reverse nasty) (tree "null")),
        ("other-known", OtherDetail "node" (tree "{\"rpc\":7}")),
        ("other-clash", OtherDetail "new" (tree "{\"type\":\"node\",\"ok\":false,\"text\":\"u\",\"degraded\":1}"))
      ]
    tree = fromJust . treeOf

databaseKinds :: [Kind]
databaseKinds =
  [ Kind "DbFileKind" plain [("array", ArrayFile), ("slots", SlotsFile), ("index", IndexFile), ("run", RunFile)],
    Kind "DbBlock" plain [("one", DbBlock 7 blockA), ("last", DbBlock maxBound blockB)],
    Kind "DbFile" plain [("full", file), ("none", bare)],
    Kind "DbStats" plain $
      [ ("one", DbStats (Just (DbBlock 7 blockA)) (Just (DbBlock 6 blockB)) 1 2 3 4 [file]),
        ("none", DbStats Nothing Nothing 0 0 0 0 []),
        ("last", DbStats Nothing (Just (DbBlock 6 blockB)) w64 w64 w64 w64 [file, bare])
      ]
  ]
  where
    file = DbFile "txs" ArrayFile True "txs.array" 1000 (Just 10) (Just 8)
    bare = DbFile nasty RunFile False nasty w64 Nothing Nothing

-- | A hash of 20 bytes.
hash20 :: Hash160
hash20 = "000102030405060708090a0b0c0d0e0f10111213"

-- | An address of each kind of the chain.
addresses :: (KnownNetwork n) => Network n -> [(String, Address n)]
addresses net =
  [("p2pkh", pubKeyAddress hash20), ("p2sh", scriptAddress hash20)]
    <> onChain
      net
      [ ("p2wpkh", witnessPubKeyAddress hash20),
        ("p2wsh", witnessScriptAddress txidA.get),
        ("p2tr", fromJust (witnessAddress 1 (B.pack [0 .. 31]))),
        ("witness-short", fromJust (witnessAddress 16 "\0\1"))
      ]
      [ ("p2sh32", script32Address txidA.get),
        ("token-aware", fromJust (cashAddress 2 (B.pack [0 .. 19]))),
        ("cash-long", fromJust (cashAddress 15 (B.replicate 64 0xff)))
      ]

-- | Output scripts, some of which carry CashTokens.
scripts :: [(String, ByteString)]
scripts =
  [ ("plain", p2pkh),
    ("empty", ""),
    ("fungible", tokens (TokenData txidA (TokenAmount 1) Nothing) <> p2pkh),
    ("most", tokens (TokenData txidA (TokenAmount 9223372036854775807) (Just (NFToken NoCapability ""))) <> p2pkh),
    ("mutable", tokens (TokenData txidA (TokenAmount 0) (Just (NFToken MutableCapability "\0\255"))) <> p2pkh),
    ( "minting",
      tokens
        ( TokenData
            txidB
            (TokenAmount 5)
            (Just (NFToken MintingCapability (B.pack [0 .. 39])))
        )
        <> p2pkh
    ),
    ("prefix-only", "\xef\1\2")
  ]
  where
    p2pkh = "\x76\xa9\x14" <> B.pack [0 .. 19] <> "\x88\xac"
    tokens = fromJust . encodeTokenPrefix

networkKinds :: forall n. (KnownNetwork n) => Network n -> [Kind]
networkKinds net =
  [ kind "Balance" plain $
      [(name, Balance a (sat 1) (sat 2) 3 4 (sat 5)) | (name, a) <- addrs]
        <> [("last", Balance p2pkh (sat w64) (sat 0) w64 0 (sat 2100000000000000))],
    kind "TokenBalance" plain $
      [ ("one", TokenBalance p2pkh txidA (TokenAmount 1) (TokenAmount 2) 3 4 5 (TokenAmount 6)),
        ("last", TokenBalance p2pkh txidA maxTokenAmount maxTokenAmount w64 w64 w64 (TokenAmount w64))
      ],
    kind "Unspent" plain $
      ("one", unspent (Just p2pkh) "\1\2")
        : [("address-" <> name, unspent (Just a) "") | (name, a) <- addrs]
          <> [("script-" <> name, unspent Nothing s) | (name, s) <- scripts]
          <> [("last", Unspent (MemRef w64) (OutPoint txidLast maxBound) (sat w64) "" Nothing)],
    kind "Unspent-list" unspentRows $
      [ ("two", [unspent (Just p2pkh) "\1", unspent (Just p2pkh) "\1"]),
        ("empty", []),
        ("mixed", zipWith unspent (cycle [Just p2pkh, Nothing]) (map snd scripts)),
        ( "long",
          [Unspent (BlockRef i i) (OutPoint txidB i) (sat (fromIntegral i)) "\1" (Just p2pkh) | i <- [1 .. 10]]
        ),
        ("one-address", [unspent (Just p2pkh) s | (_, s) <- scripts]),
        ("one-script", [unspent (Just a) "\1" | (_, a) <- addrs]),
        ( "rows",
          [ unspent a s
          | (a, s) <-
              [ (Just p2pkh, withTokens),
                (Just p2pkh, withTokens),
                (Just p2sh, withTokens),
                (Nothing, withTokens),
                (Nothing, withTokens),
                (Nothing, ""),
                (Just p2pkh, ""),
                (Just p2pkh, ""),
                (Just p2pkh, withTokens)
              ]
          ]
        )
      ],
    kind "BlockData" plain $
      [ ("small", block 8590065666 [txidB]),
        ( "last",
          BlockData
            maxBound
            False
            (2 ^ (256 :: Int))
            lastHeader
            maxBound
            maxBound
            []
            (sat w64)
            (sat w64)
            (sat w64)
        ),
        ("work-negative", block (-1) []),
        ("long", block 1 (take 12 (cycle [txidA, txidB])))
      ],
    kind "StoreInput" plain (inputs <> spends),
    kind "StoreOutput" plain $
      [ ("one", StoreOutput (sat 1) "\1\2" (Just (Spender txidB 7)) (Just p2pkh)),
        ("none", StoreOutput (sat w64) "" Nothing Nothing)
      ]
        <> [("script-" <> name, StoreOutput (sat 0) s Nothing Nothing) | (name, s) <- scripts],
    kind "Transaction" plain $
      [ ("small", tx),
        ("empty", tx {inputs = [], outputs = [], block = MemRef 1} :: Transaction n),
        ("last", lastTx),
        ("scripts", tx {inputs = map snd spends, block = MemRef 2} :: Transaction n)
      ],
    kind "SerialList-Transaction" (codec (serialListJson transactionJson)) $
      [("two", SerialList [tx, tx]), ("empty", SerialList [])],
    kind "XPubBal" plain $
      [ ("one", XPubBal [0, 5] balance),
        ("empty", XPubBal [] balance),
        ("last", XPubBal [maxBound, 0, maxBound] balance)
      ],
    kind "XPubUnspent" plain $
      [("one", XPubUnspent (unspent (Just p2pkh) "\1") [1, 2]), ("empty", XPubUnspent (unspent Nothing "") [])],
    kind "EventCommand" plain $
      [ ("watch", EventWatch [p2pkh]),
        ("watch-none", EventWatch []),
        ("watch-all", EventWatch (map snd addrs)),
        ("unwatch", EventUnwatch [p2pkh]),
        ("filterload", EventFilterLoad (BloomFilter (Seq.fromList [0, 0x7f, 0xff]) 11 5 BloomUpdateAll)),
        ("filterload-none", EventFilterLoad (BloomFilter Seq.empty 0 0 BloomUpdateNone)),
        ("filterload-last", EventFilterLoad (BloomFilter (Seq.singleton 1) 50 maxBound BloomUpdateP2PubKeyOnly)),
        ("filteradd", EventFilterAdd "\0\255"),
        ("filteradd-empty", EventFilterAdd ""),
        ("filterclear", EventFilterClear),
        ("all", EventAll),
        ("none", EventNone)
      ]
        <> [("watch-xpub-" <> show d, EventWatchXPub (XPubSpec exampleXPub d)) | d <- [minBound .. maxBound]]
        <> [("unwatch-xpub-" <> show d, EventUnwatchXPub (XPubSpec exampleXPub d)) | d <- [minBound .. maxBound]],
    kind "RawBlocks" (streamed (answer (getBlockHeightRaw @n))) [("empty", []), ("genesis", [genesis])],
    kind "RawBlock" (streamed (answer (getBlockRaw net))) [("two-parts", ["\0\1\2", "\xfe\xff"]), ("empty", [])]
  ]
  where
    kind :: String -> Form a -> [(String, a)] -> Kind
    kind name = Kind (name <> "." <> net.name)
    addrs = addresses net
    p2pkh = pubKeyAddress hash20 :: Address n
    p2sh = scriptAddress hash20 :: Address n
    withTokens = fromJust (lookup "mutable" scripts)
    balance = Balance p2pkh (sat 1) (sat 2) 3 4 (sat 5)
    unspent a s = Unspent (BlockRef 1 2) (OutPoint txidA 3) (sat 4) s a
    header = BlockHeader 1 blockA txidB.get 1231469665 0x1d00ffff 2573394689
    lastHeader = BlockHeader maxBound blockB txidLast.get maxBound maxBound maxBound
    block w ts = BlockData 1 True w header 215 860 ts (sat 50) (sat 0) (sat 50) :: BlockData n
    genesis = Block {header = header, txs = []} :: Block n
    spend = spendOf "\2"
    spendOf s = StoreInput (OutPoint txidB 1) (Sequence 5) "\1" s (sat 9) [] (Just p2pkh)
    spends = [("script-" <> name, spendOf s) | (name, s) <- scripts]
    inputs =
      [ ("spend", spend),
        ( "spend-last",
          StoreInput
            (OutPoint txidLast maxBound)
            (Sequence maxBound)
            ""
            ""
            (sat w64)
            ["", "\xab", "\0\0"]
            Nothing
        ),
        ("coinbase", StoreCoinbase nullOutPoint (Sequence maxBound) "\4\xff" []),
        ("coinbase-witness", StoreCoinbase nullOutPoint (Sequence 0) "" [B.replicate 32 0])
      ]
    tx =
      Transaction
        { block = BlockRef 1 0,
          version = 2,
          locktime = LockTime 0,
          inputs = [spend],
          outputs = [StoreOutput (sat 1) "\1" Nothing (Just p2pkh)],
          deleted = False,
          rbf = False,
          timestamp = 1231469665,
          txid = txidA,
          size = 100,
          weight = 400,
          fee = sat 8
        }
    lastTx =
      Transaction
        { block = MemRef w64,
          version = maxBound,
          locktime = LockTime maxBound,
          inputs = map snd inputs,
          outputs = [StoreOutput (sat w64) s (Just (Spender txidB maxBound)) Nothing | (_, s) <- scripts],
          deleted = True,
          rbf = True,
          timestamp = w64,
          txid = txidLast,
          size = maxBound,
          weight = maxBound,
          fee = sat w64
        }

-- | A form of a stream, for the list of its items.
streamed :: Form (Stream a) -> Form [a]
streamed f = Form (f.encoded . streamOf) (fmap items . f.decoded) (f.beside . streamOf)
  where
    items = \case
      InHand xs -> xs
      _ -> error "a whole answer read as pages"

usd, btcSymbol :: BinfoSymbol
usd = BinfoSymbol "USD" "$" "U.S. dollar" 1743.25 False True
btcSymbol = BinfoSymbol "BTC" "BTC" nasty 100000000 True False

blockInfo :: BinfoBlockInfo
blockInfo = BinfoBlockInfo blockA 7 1231469665 7

binfoCommon :: [Kind]
binfoCommon =
  [ Kind "BinfoTxId" plain [("hash", BinfoTxIdHash txidA), ("index", BinfoTxIdIndex 5), ("last", BinfoTxIdIndex w64)],
    Kind
      "BinfoShortBal"
      plain
      [ ("one", BinfoShortBal (sat 1) 2 (sat 3)),
        ("last", BinfoShortBal (sat w64) w64 (sat w64))
      ],
    Kind "BinfoShortBals" (answer (getBinfoBalance @'Btc)) $
      [ ("one", HashMap.fromList [("a", BinfoShortBal (sat 1) 2 (sat 3))]),
        ("nasty", HashMap.fromList [(nasty, BinfoShortBal (sat 1) 2 (sat 3))]),
        ("empty", HashMap.empty)
      ],
    Kind
      "BinfoWallet"
      plain
      [ ("one", BinfoWallet (sat 1) 2 3 (sat 4) (sat 5)),
        ("last", BinfoWallet (sat w64) w64 w64 (sat w64) (sat w64))
      ],
    Kind
      "BinfoSpender"
      plain
      [ ("index", BinfoSpender (BinfoTxIdIndex 5) 1),
        ("hash", BinfoSpender (BinfoTxIdHash txidA) maxBound)
      ],
    Kind "BinfoSymbol" plain $
      ("one", usd)
        : ("nasty", btcSymbol)
        : [(name, BinfoSymbol "USD" "$" "U.S. dollar" d False True) | (name, d) <- doubles],
    Kind "BinfoInfo" plain $
      [ ("one", BinfoInfo 0 1743.25 usd btcSymbol blockInfo),
        ("last", BinfoInfo maxBound 0 usd btcSymbol (BinfoBlockInfo blockB maxBound maxBound maxBound))
      ],
    Kind "BinfoBlockInfo" plain [("one", blockInfo), ("last", BinfoBlockInfo blockB maxBound maxBound maxBound)],
    Kind "BinfoRate" plain $
      ("one", BinfoRate 1713571767 57321.5 1.25)
        : ("last", BinfoRate w64 0 0)
        : [(name, BinfoRate 1 d d) | (name, d) <- doubles],
    Kind
      "BinfoTicker"
      plain
      [ ("one", BinfoTicker 1.5 2.5 3.5 4.5 "USD"),
        ("nasty", BinfoTicker 0 0.1 1.0e-7 1.0e30 nasty)
      ],
    Kind "BinfoHistory" plain $
      [ ("one", history),
        ("odd", BinfoHistory nasty "" "received" (-1) 0 1.0e-8 21000000 txidLast 0.1)
      ],
    Kind "BinfoHistory-list" (streamed (answer (getBinfoHistory @'Btc))) [("two", [history, history]), ("empty", [])],
    Kind "BinfoHeader" plain $
      [ ("one", BinfoHeader blockA 1231469665 1 1 [BinfoTxIdIndex 5, BinfoTxIdHash txidA]),
        ("last", BinfoHeader blockB maxBound maxBound maxBound [])
      ]
  ]
  where
    history = BinfoHistory "2024-04-20" "00:09:27 GMT +00:00" "sent" (-0.5) (-1.25) 2.5 64000.5 txidA 0.0001

binfoKinds :: forall n. (KnownNetwork n) => Network n -> [Kind]
binfoKinds net =
  [ kind "BinfoBalance" plain balances,
    kind "BinfoBalance-legacy" (marshalled BinfoLegacyAddr) balances,
    kind "BinfoMultiAddr" plain $
      [ ("small", multi True),
        ("legacy", multi False),
        ("empty", BinfoMultiAddr [] wallet [] info False False)
      ],
    kind "BinfoRawAddr" plain $
      ("small", BinfoRawAddr (BinfoAddr p2pkh) (sat 1) 2 3 (sat 4) 5 [])
        : ("xpub", BinfoRawAddr (BinfoXpub exampleXPub) (sat w64) w64 w64 (sat w64) minBound [bare])
        : [(name, BinfoRawAddr (BinfoAddr a) (sat 0) 0 0 (sat 0) maxBound []) | (name, a) <- addrs],
    kind "BinfoUnspent" plain unspents,
    kind "BinfoUnspents" plain [("two", BinfoUnspents (map snd (take 2 unspents))), ("empty", BinfoUnspents [])],
    kind "BinfoBlock" plain blocks,
    kind "BinfoBlock-head" (codec binfoBlockHeadJson) (take 1 blocks),
    kind "BinfoBlocks" (codec binfoBlocksJson) [("one", [block]), ("empty", [])],
    kind "BinfoBlock-parts" (blockParts (answer (getBinfoBlock @n))) $
      [("two", parts), ("no-transactions", take 1 parts)],
    kind "BinfoBlocks-parts" (streamed (answer (getBinfoBlockHeight @n))) $
      [("one", parts), ("two", parts <> parts), ("empty", [])],
    kind "BinfoTx" plain $
      [ ("small", tx),
        ("balance", txWith p2pkh (Just (-5, 6))),
        ("balance-ends", txWith p2pkh (Just (minBound, maxBound))),
        ("mempool", tx {rbf = True, doubleSpend = True, blockIndex = Nothing, blockHeight = Nothing} :: BinfoTx n),
        ("height-only", tx {blockIndex = Nothing} :: BinfoTx n),
        ("relayed-nasty", tx {relayed = "\xc3\xa9\"\n\0"} :: BinfoTx n),
        ("relayed-not-utf8", tx {relayed = "a\xff\xc3"} :: BinfoTx n),
        ( "last",
          BinfoTx
            { txid = txidLast,
              version = maxBound,
              inputCount = maxBound,
              outputCount = maxBound,
              size = maxBound,
              weight = maxBound,
              fee = sat w64,
              relayed = "",
              locktime = LockTime maxBound,
              index = BinfoTxIdHash txidLast,
              doubleSpend = False,
              rbf = False,
              balance = Nothing,
              timestamp = w64,
              blockIndex = Just maxBound,
              blockHeight = Just maxBound,
              inputs = [],
              outputs = []
            }
        )
      ],
    kind "BinfoTx-legacy" (marshalled BinfoLegacyAddr) [("small", tx)],
    kind "BinfoTxInput" plain $
      [ ("one", input),
        ("last", BinfoTxInput (Sequence maxBound) "\0\xff" "" maxBound (output Nothing Nothing))
      ],
    kind "BinfoTxInput-legacy" (marshalled BinfoLegacyAddr) [("one", input)],
    kind "BinfoTxOutput" plain outputs,
    kind "BinfoTxOutput-legacy" (marshalled BinfoLegacyAddr) outputs,
    kind "BinfoXPubPath" plain [("one", path), ("root", BinfoXPubPath exampleXPub Deriv)],
    kind "BinfoMempool" plain [("one", BinfoMempool [bare]), ("empty", BinfoMempool [])]
  ]
  where
    kind :: String -> Form a -> [(String, a)] -> Kind
    kind name = Kind (name <> "." <> net.name)
    addrs = addresses net
    p2pkh = pubKeyAddress hash20 :: Address n
    path = BinfoXPubPath exampleXPub (Deriv :/ idx 0 :/ idx 5) :: BinfoXPubPath n
    balances =
      ("address", BinfoAddrBalance p2pkh 1 (sat 2) (sat 3) (sat 4))
        : ("xpub", BinfoXPubBalance exampleXPub 1 (sat 2) (sat 3) (sat 4) 5 6)
        : ("xpub-last", BinfoXPubBalance exampleXPub w64 (sat w64) (sat w64) (sat w64) maxBound maxBound)
        : [(name, BinfoAddrBalance a w64 (sat w64) (sat w64) (sat w64)) | (name, a) <- addrs]
    wallet = BinfoWallet (sat 1) 2 3 (sat 4) (sat 5)
    info = BinfoInfo 0 1743.25 usd btcSymbol blockInfo
    multi = BinfoMultiAddr (map snd (take 2 balances)) wallet [bare] info True
    unspents =
      [ ("one", BinfoUnspent txidA 1 "\1\2" (sat 5) 6 (BinfoTxIdIndex 7) Nothing),
        ("xpub", BinfoUnspent txidA 1 "\1" (sat 256) 0 (BinfoTxIdHash txidA) (Just path)),
        ("last", BinfoUnspent txidLast maxBound "" (sat w64) maxBound (BinfoTxIdIndex w64) Nothing),
        ("zero", BinfoUnspent txidZero 0 "" (sat 0) minBound (BinfoTxIdIndex 0) Nothing)
      ]
    block = blockWith [blockB] [bare]
    blockWith next = BinfoBlock blockA 1 blockB txidA.get 1231469665 2 next (sat 3) 4 1 5 6 True 7 8
    blocks =
      [ ("small", block),
        ( "last",
          BinfoBlock
            blockB
            maxBound
            blockA
            txidLast.get
            maxBound
            maxBound
            []
            (sat w64)
            maxBound
            maxBound
            maxBound
            maxBound
            False
            maxBound
            maxBound
            []
        ),
        ("two", blockWith [blockA, blockB] [tx, bare])
      ]
    parts = [Opens (blockWith [blockB] []), Inside tx, Inside bare]
    output = BinfoTxOutput 0 True (sat 9) 1 (BinfoTxIdIndex 7) "\1\2" [BinfoSpender (BinfoTxIdIndex 8) 2]
    outputs =
      ("one", output (Just p2pkh) Nothing)
        : ("none", BinfoTxOutput minBound False (sat w64) maxBound (BinfoTxIdHash txidA) "" [] Nothing Nothing)
        : ("xpub", output Nothing (Just path))
        : [(name, output (Just a) Nothing) | (name, a) <- addrs]
    input = BinfoTxInput (Sequence 5) "" "\3" 0 (output (Just p2pkh) Nothing)
    tx = txWith p2pkh Nothing
    -- a transaction without its inputs and outputs, for what holds some
    bare = tx {inputCount = 0, outputCount = 0, inputs = [], outputs = []} :: BinfoTx n
    txWith a balance =
      BinfoTx
        { txid = txidA,
          version = 1,
          inputCount = 1,
          outputCount = 1,
          size = 100,
          weight = 400,
          fee = sat 8,
          relayed = "0.0.0.0",
          locktime = LockTime 0,
          index = BinfoTxIdIndex 7,
          doubleSpend = False,
          rbf = False,
          balance,
          timestamp = 1231469665,
          blockIndex = Just 1,
          blockHeight = Just 1,
          inputs = [input],
          outputs = [output (Just a) Nothing]
        }

-- | The answer of a block of Blockchain.info in JSON, not in hexadecimal.
blockParts ::
  Form (Either (Stream (Part (BinfoBlock n) (BinfoTx n))) (Stream ByteString)) ->
  Form [Part (BinfoBlock n) (BinfoTx n)]
blockParts f = streamed (Form (f.encoded . Left) (f.decoded >=> either Just (const Nothing)) (f.beside . Left))
