{-# LANGUAGE GHC2024 #-}
{-# LANGUAGE DataKinds #-}
{-# LANGUAGE OverloadedRecordDot #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE TypeApplications #-}
{-# LANGUAGE NoFieldSelectors #-}

-- | The bytes of the types that the server keeps in its database. Store 2
-- stores them as the @Serial@ instances of the earlier versions wrote them,
-- and the Persist instances must write the same ones. Each type has a
-- writer here that does not use its instance: a count is 64 bits and
-- big-endian, a number is big-endian, a flag or an absent value is one
-- byte, and a block position is written as its distance from the maximum,
-- so that newer is first. The types of haskoin-core inside them are written
-- by 'encodeSerial'; haskoin-core has the tests of those.
module Haskoin.Store.BytesSpec (spec) where

import Data.Bits (shiftR)
import Data.ByteString (ByteString)
import Data.ByteString qualified as B
import Data.ByteString.Builder (Builder, byteString, toLazyByteString, word32BE, word64BE, word8)
import Data.ByteString.Lazy qualified as BL
import Data.IntMap qualified as IntMap
import Data.List (unfoldr)
import Data.Persist (Persist)
import Data.Word (Word8)
import Haskoin
import Haskoin.Store.Data
import Haskoin.Store.Gen
import Haskoin.Store.Laws (anyNet)
import Test.Hspec
import Test.Hspec.QuickCheck (prop)
import Test.QuickCheck

built :: Builder -> ByteString
built = BL.toStrict . toLazyByteString

-- | A type of haskoin-core, as haskoin-core writes it.
core :: (Persist a) => a -> Builder
core = byteString . encodeSerial

-- | A count, or the length of bytes: 64 bits, big-endian.
count :: Int -> Builder
count = word64BE . fromIntegral

flag :: Bool -> Builder
flag b = word8 (if b then 1 else 0)

sat :: Satoshi -> Builder
sat = word64BE . (.get)

lengthBytes :: ByteString -> Builder
lengthBytes bs = count (B.length bs) <> byteString bs

list :: (a -> Builder) -> [a] -> Builder
list f xs = count (length xs) <> foldMap f xs

maybeOf :: (a -> Builder) -> Maybe a -> Builder
maybeOf _ Nothing = word8 0
maybeOf f (Just x) = word8 1 <> f x

-- | A number: 0x00 and 32 bits if it fits, else 0x01, the sign, the length
-- and the bytes of its absolute value, least significant first.
integer :: Integer -> Builder
integer n
  | n >= -(2 ^ (31 :: Int)) && n < 2 ^ (31 :: Int) = word8 0 <> word32BE (fromIntegral n)
  | otherwise =
      word8 1 <> word8 (if n < 0 then 0xff else 0x01) <> lengthBytes (B.pack digits)
  where
    digits = unfoldr (\m -> if m == 0 then Nothing else Just (fromIntegral m :: Word8, m `shiftR` 8)) (abs n)

intMap :: (a -> Builder) -> IntMap.IntMap a -> Builder
intMap f m = count (IntMap.size m) <> mconcat [word64BE (fromIntegral k) <> f v | (k, v) <- IntMap.toAscList m]

blockRef :: BlockRef -> Builder
blockRef MemRef {timestamp = t} = word8 0 <> word64BE (maxBound - t)
blockRef BlockRef {height = h, position = p} =
  word8 1 <> word32BE (maxBound - h) <> word32BE (maxBound - p)

deriveType :: DeriveType -> Builder
deriveType DeriveNormal = word8 0
deriveType DeriveP2SH = word8 1
deriveType DeriveP2WPKH = word8 2
deriveType DeriveP2TR = word8 3

balance :: (KnownNetwork n) => Balance n -> Builder
balance b =
  core b.address
    <> mconcat (map sat [b.confirmed, b.unconfirmed])
    <> word64BE b.utxo
    <> word64BE b.txs
    <> sat b.received

spender :: Spender -> Builder
spender s = core s.txid <> word32BE s.index

prev :: Prev -> Builder
prev p = lengthBytes p.script <> sat p.value

-- | Writes the bytes of a value, and the value reads back from them.
same :: (Persist a, Eq a, Show a) => (a -> Builder) -> a -> Property
same ref x =
  encodeSerial x
    === built (ref x)
    .&&. decodeSerial (built (ref x))
      === Right x

netSame :: (Persist (f n), Eq (f n), Show (f n)) => (f n -> Builder) -> f n -> Property
netSame = same

spec :: Spec
spec = describe "Bytes of the database" $ do
  describe "fixed bytes" $ do
    it "BlockRef of a block" $
      encodeSerial (BlockRef {height = 1, position = 2})
        `shouldBe` B.pack [0x01, 0xff, 0xff, 0xff, 0xfe, 0xff, 0xff, 0xff, 0xfd]
    it "BlockRef of the mempool" $
      encodeSerial (MemRef 5)
        `shouldBe` B.pack [0x00, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xfa]
    it "DeriveType" $
      map encodeSerial [DeriveNormal, DeriveP2SH, DeriveP2WPKH, DeriveP2TR]
        `shouldBe` map B.singleton [0, 1, 2, 3]
    it "Spender" $
      encodeSerial (Spender (either error id (decodeSerial (B.replicate 32 0xab))) 0x01020304)
        `shouldBe` B.replicate 32 0xab <> B.pack [1, 2, 3, 4]
    it "Prev" $
      encodeSerial (Prev (B.pack [0xaa, 0xbb]) (Satoshi 0x0102))
        `shouldBe` B.pack [0, 0, 0, 0, 0, 0, 0, 2, 0xaa, 0xbb, 0, 0, 0, 0, 0, 0, 1, 2]
  describe "written as the earlier versions wrote them" $ do
    prop "BlockRef" $ same blockRef
    prop "TxRef" $ same (\(r :: TxRef) -> blockRef r.block <> core r.txid)
    prop "Spender" $ same spender
    prop "Prev" $ same prev
    prop "DeriveType" $ forAll (anyNet arbitraryDeriveType) (same deriveType)
    prop "XPubSpec" $
      forAll (anyNet arbitraryXPubSpec) $
        same $ \(x :: XPubSpec) ->
          let k = x.key
           in word8 k.depth
                <> core k.parent
                <> word32BE k.index
                <> core k.chain
                <> byteString k.key.get
                <> deriveType x.deriv
    prop "Balance" $ property (anyNet (\n -> netSame balance <$> arbitraryBalance n))
    prop "TokenBalance" $
      property $
        anyNet $ \n ->
          netSame
            ( \b ->
                core b.address
                  <> core b.category
                  <> word64BE b.confirmedTokens.get
                  <> word64BE b.unconfirmedTokens.get
                  <> word64BE b.nfts
                  <> word64BE b.tokenUtxo
                  <> word64BE b.tokenTxs
                  <> word64BE b.receivedTokens.get
            )
            <$> arbitraryTokenBalance n
    prop "Unspent" $
      property $
        anyNet $ \n ->
          netSame
            ( \u ->
                blockRef u.block
                  <> core u.outpoint
                  <> sat u.value
                  <> lengthBytes u.script
                  <> maybeOf core u.address
            )
            <$> arbitraryUnspent n
    prop "BlockData" $
      property $
        anyNet $ \(_ :: Network n) ->
          netSame
            ( \b ->
                word32BE b.height
                  <> flag b.main
                  <> integer b.work
                  <> core b.header
                  <> word32BE b.size
                  <> word32BE b.weight
                  <> list core b.txs
                  <> mconcat (map sat [b.outputs, b.fee, b.subsidy])
            )
            <$> (arbitrary :: Gen (BlockData n))
    prop "TxData" $
      property $
        anyNet $ \(_ :: Network n) ->
          netSame
            ( \t ->
                blockRef t.block
                  <> core t.tx
                  <> intMap prev t.prevs
                  <> flag t.deleted
                  <> flag t.rbf
                  <> word64BE t.timestamp
                  <> intMap spender t.spenders
            )
            <$> (arbitraryTxData :: Gen (TxData n))
    prop "XPubBal" $
      property $
        anyNet $ \n ->
          netSame (\b -> list word32BE b.path <> balance b.balance) <$> arbitraryXPubBal n
