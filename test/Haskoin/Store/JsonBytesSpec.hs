{-# LANGUAGE GHC2024 #-}
{-# LANGUAGE DataKinds #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE OverloadedRecordDot #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE RecordWildCards #-}
{-# LANGUAGE NoFieldSelectors #-}

-- | The bytes of the JSON of the records that long lists are made of. Their
-- encoders write into the buffer by themselves, several fields after one
-- check of the room that they may take. So each is compared with the encoders of bytewise, given
-- the same fields one by one, and is run in buffers of every length: one that
-- counts its room too small writes past the end of some of them.
module Haskoin.Store.JsonBytesSpec (spec) where

import Chains
import Control.Exception (evaluate)
import Control.Monad (forM_, unless)
import Data.ByteString (ByteString)
import Data.ByteString qualified as B
import Data.ByteString.Builder (Builder, byteString, toLazyByteString)
import Data.ByteString.Builder.Extra (BufferWriter, Next (..), runBuilder, smallChunkSize)
import Data.ByteString.Lazy qualified as LB
import Data.Bytewise.Json (ToJSON)
import Data.Bytewise.Json qualified as A
import Data.Bytewise.Json qualified as E
import Data.Maybe (catMaybes, fromJust, isJust, listToMaybe)
import Data.Proxy (Proxy (..))
import Data.String (fromString)
import Foreign (allocaBytes, castPtr, fillBytes, plusPtr)
import Haskoin
import Haskoin.Store.Data
import Haskoin.Store.Gen
import Haskoin.Util.Arbitrary
import System.Mem (getAllocationCounter)
import Test.Hspec
import Test.Hspec.QuickCheck (prop)
import Test.QuickCheck

spec :: Spec
spec = describe "Bytes of the JSON" $ do
  describe "are those of the plain encoders for the same fields" $ do
    prop "BlockRef" $ forAll place $ \r -> encoded r === built (blockRef r)
    prop "TxRef" $ forAll (TxRef <$> place <*> arbitraryTxHash) $ \r -> encoded r === built (txRef r)
    prop "Balance" $ eachChain $ \net -> forAll (anyBalance net) $ \b -> encoded b === built (balance b)
    prop "Unspent" $ eachChain $ \net -> forAll (anyUnspent net) $ \u -> encoded u === built (unspent u)
    prop "a list of Unspent" $ eachChain $ \net -> forAll (unspentRows net) $ \us ->
      map (LB.toStrict . toLazyByteString) (unspentJsonList us) === map (built . unspent) us

  describe "stay within the buffer, whatever its length" $ do
    it "BlockRef" $ mapM_ (staysWithin writer (built . blockRef)) places
    it "TxRef" $ mapM_ (staysWithin writer (built . txRef)) [TxRef r lastTxid | r <- places]
    it "Balance" $ sequence_ $ chains $ \net ->
      mapM_ (staysWithin writer (built . balance)) (endBalances net)
    it "Unspent" $ sequence_ $ chains $ \net ->
      mapM_ (staysWithin writer (built . unspent)) (endUnspents net)
    it "a list of Unspent" $ sequence_ $ chains $ \net ->
      mapM_ (staysWithin (mconcat . unspentJsonList) (foldMap (built . unspent))) (endRows net)

  -- the bytes allocated for each output, of which a build with no
  -- optimisation has many more: only counts of one build are compared
  describe "a list of Unspent" $ do
    it "makes the texts that a row shares in less than a buffer" $ sequence_ $ chains $ \net ->
      forM_ (kinds net) $ \kind -> do
        let row count h = [paying kind h B.empty n | n <- [1 .. count]]
            inRowsOf count = perOutput unspentJsonList (concatMap (row count) [1 .. outputs `div` count])
        pairs <- inRowsOf 2
        one <- inRowsOf outputs
        2 * (pairs - one) `shouldSatisfy` (< smallChunkSize)
    it "makes the text of an address once for its outputs in a row, whatever their scripts" $
      sequence_ $
        chains $ \net -> do
          let us = [paying (p2pkhAddr `onNetwork` net) 1 (tokens n) n | n <- [1 .. outputs]]
              byHand = byteString (foldMap addrJsonBytes (listToMaybe us >>= (.address)))
          listed <- perOutput unspentJsonList us
          each <- perOutput (map writer) us
          shared <- perOutput (map (unspentJsonWith byHand)) us
          -- nearer to the text made once by hand than to one made for each
          (listed, shared, each) `shouldSatisfy` \_ -> listed - shared < each - listed
  where
    outputs = 3000
    -- of the addresses that most outputs pay
    kinds :: (KnownNetwork n) => Network n -> [Hash160 -> Address n]
    kinds net = p2pkhAddr : onChain net [p2wpkhAddr] []
    onNetwork :: (Hash160 -> Address n) -> Network n -> Hash160 -> Address n
    onNetwork kind _ = kind
    -- an output for the hash of a number, with so many satoshis, and with
    -- these bytes in front of its script
    paying :: (Hash160 -> Address n) -> Int -> ByteString -> Int -> Unspent n
    paying kind h front n =
      let address = kind (fromString (reverse (take 40 (reverse (show h) <> repeat '0'))))
       in Unspent
            { block = BlockRef 900000 (fromIntegral n),
              outpoint = OutPoint lastTxid (fromIntegral n),
              value = Satoshi (fromIntegral n),
              script = front <> fromJust (addressToScriptBS address),
              address = Just address
            }
    tokens n = encodeSerial TokenData {category = lastTxid, amount = TokenAmount (fromIntegral n), nft = Nothing}

-- | What a value is written as.
encoded :: (ToJSON a) => a -> ByteString
encoded = built . A.toEncoding

writer :: (ToJSON a) => a -> Builder
writer = E.fromEncoding . A.toEncoding

built :: A.Encoding -> ByteString
built = LB.toStrict . E.encodingToLazyByteString

-- | A writer gives the bytes of another one, and writes none past the end of
-- a buffer, in buffers of every length up to one that holds them all with
-- room to spare.
staysWithin :: (Show a) => (a -> Builder) -> (a -> ByteString) -> a -> Expectation
staysWithin write reference x =
  forM_ [1 .. 2 * B.length bytes] $ \size -> do
    result <- inBuffers size (write x)
    unless (result == Just bytes) $
      expectationFailure ("in buffers of " <> show size <> " bytes: " <> show result <> ", for " <> show x)
  where
    bytes = reference x

-- | What a builder writes in buffers of so many bytes, or of as many as it
-- asks for, or 'Nothing' if it writes past the end of one.
inBuffers :: Int -> Builder -> IO (Maybe ByteString)
inBuffers size = go size . runBuilder
  where
    go :: Int -> BufferWriter -> IO (Maybe ByteString)
    go room write = do
      (bytes, past, next) <- allocaBytes (room + beyond) $ \buffer -> do
        fillBytes (buffer `plusPtr` room) untouched beyond
        (count, next) <- write buffer room
        bytes <- B.packCStringLen (castPtr buffer, count)
        past <- B.packCStringLen (castPtr buffer `plusPtr` room, beyond)
        return (bytes, past, next)
      if past /= B.replicate beyond untouched
        then return Nothing
        else
          fmap (bytes <>) <$> case next of
            Done -> return (Just B.empty)
            More least write' -> go (max least size) write'
            Chunk chunk write' -> fmap (chunk <>) <$> go size write'
    -- more than any value here takes, and a byte that no JSON here has
    beyond = 4096
    untouched = 0xff

-- | The bytes allocated for each output, to write a list of them.
perOutput :: (KnownNetwork n) => ([Unspent n] -> [Builder]) -> [Unspent n] -> IO Int
perOutput write us = do
  -- the values are made by the first run, and are not counted
  _ <- written (map writer us)
  start <- getAllocationCounter
  _ <- written (write us)
  end <- getAllocationCounter
  return (fromIntegral (start - end) `div` length us)
  where
    written = evaluate . LB.length . toLazyByteString . mconcat
{-# NOINLINE perOutput #-}

-----------------------------------------
-- The records written field by field --
-----------------------------------------

blockRef :: BlockRef -> A.Encoding
blockRef = \case
  BlockRef {height, position} -> E.pairs ("height" `E.pair` E.word32 height <> "position" `E.pair` E.word32 position)
  MemRef {timestamp} -> E.pairs ("mempool" `E.pair` E.word64 timestamp)

txRef :: TxRef -> A.Encoding
txRef r = E.pairs ("txid" `E.pair` E.text (txHashToHex r.txid) <> "block" `E.pair` blockRef r.block)

balance :: (KnownNetwork n) => Balance n -> A.Encoding
balance b =
  E.pairs $
    mconcat
      [ "address" `E.pair` E.text (addrToText b.address),
        "confirmed" `E.pair` E.word64 b.confirmed.get,
        "unconfirmed" `E.pair` E.word64 b.unconfirmed.get,
        "utxo" `E.pair` E.word64 b.utxo,
        "txs" `E.pair` E.word64 b.txs,
        "received" `E.pair` E.word64 b.received.get
      ]

unspent :: forall n. (KnownNetwork n) => Unspent n -> A.Encoding
unspent u =
  E.pairs $
    mconcat $
      [ "address" `E.pair` maybe E.null_ (E.text . addrToText) u.address,
        "block" `E.pair` blockRef u.block,
        "txid" `E.pair` E.text (txHashToHex u.outpoint.hash),
        "index" `E.pair` E.word32 u.outpoint.index,
        "pkscript" `E.pair` E.text (encodeHex u.script),
        "value" `E.pair` E.word64 u.value.get
      ]
        <> ["token" `E.pair` A.toEncoding (scriptTokens net u.script) | isJust (networkOf net).cashAddrPrefix]
  where
    net = Proxy @n

-----------------------
-- Values of a field --
-----------------------

-- | A number of any length, the first and the last one often.
number :: (Integral a, Bounded a) => Gen a
number = oneof [elements [minBound, maxBound], arbitraryBoundedIntegral, arbitrarySizedBoundedIntegral]

place :: Gen BlockRef
place = oneof [BlockRef <$> number <*> number, MemRef <$> number]

anyBalance :: (KnownNetwork n) => Network n -> Gen (Balance n)
anyBalance _ =
  Balance
    <$> arbitraryAddress
    <*> (Satoshi <$> number)
    <*> (Satoshi <$> number)
    <*> number
    <*> number
    <*> (Satoshi <$> number)

-- | An output of an address or of none, with a script that has tokens or not.
anyUnspent :: (KnownNetwork n) => Network n -> Gen (Unspent n)
anyUnspent _ = do
  block <- place
  outpoint <- OutPoint <$> arbitraryTxHash <*> number
  value <- Satoshi <$> number
  script <- oneof [pure B.empty, arbitraryBS1, (<>) . encodeSerial <$> arbitraryTokenData <*> arbitraryBS1]
  address <- arbitraryMaybe arbitraryAddress
  return Unspent {..}

-- | Outputs in rows of one address and script, of one of the two, and of
-- neither.
unspentRows :: forall n. (KnownNetwork n) => Network n -> Gen [Unspent n]
unspentRows net = concat <$> small (anyUnspent net >>= small1 . like)
  where
    like :: Unspent n -> Gen (Unspent n)
    like first = do
      other <- anyUnspent net
      (script, address) <-
        frequency
          [ (4, pure (first.script, first.address)),
            (1, pure (first.script, other.address)),
            (1, pure (other.script, first.address))
          ]
      return Unspent {block = other.block, outpoint = other.outpoint, value = other.value, script, address}

--------------------------------
-- The first and last values --
--------------------------------

places :: [BlockRef]
places = [BlockRef 0 0, BlockRef maxBound maxBound, MemRef 0, MemRef maxBound]

lastTxid :: TxHash
lastTxid = fromString (replicate 64 'f')

endBalances :: (KnownNetwork n) => Network n -> [Balance n]
endBalances net =
  [Balance a (Satoshi v) (Satoshi v) v v (Satoshi v) | a <- endAddresses net, v <- [minBound, maxBound]]

endUnspents :: (KnownNetwork n) => Network n -> [Unspent n]
endUnspents net = concatMap (endUnspentsOf net) endScripts

-- | Rows of an address, or of none, with the script of the first output again
-- and then another.
endRows :: (KnownNetwork n) => Network n -> [[Unspent n]]
endRows net =
  [ [u, u, v]
  | (script, other) <- zip endScripts (reverse endScripts),
    (u, v) <- zip (endUnspentsOf net script) (endUnspentsOf net other)
  ]

-- | No script, and one with tokens that have every field.
endScripts :: [ByteString]
endScripts = [B.empty, tokens <> B.replicate 35 0xff]
  where
    tokens =
      encodeSerial
        TokenData
          { category = lastTxid,
            amount = maxTokenAmount,
            nft = Just (NFToken MintingCapability (B.replicate 40 0xff))
          }

endUnspentsOf :: (KnownNetwork n) => Network n -> ByteString -> [Unspent n]
endUnspentsOf net script =
  [ Unspent {block, outpoint = OutPoint lastTxid index, value = Satoshi value, script, address}
  | block <- places,
    (index, value) <- [(minBound, minBound), (maxBound, maxBound)],
    address <- Nothing : map Just (endAddresses net)
  ]

-- | The addresses of the shortest and of the longest text of a chain.
endAddresses :: (KnownNetwork n) => Network n -> [Address n]
endAddresses net =
  onChain
    net
    (catMaybes [witnessAddress 1 (B.pack [0, 0]), witnessAddress 16 (B.replicate 40 0xff)])
    (catMaybes [cashAddress 0 (B.replicate 20 0), cashAddress 15 (B.replicate 64 0xff)])
