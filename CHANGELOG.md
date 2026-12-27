# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](http://keepachangelog.com/en/1.0.0/)
and this project adheres to the
[Haskell Package Versioning Policy](https://pvp.haskell.org/).

## [Unreleased]

### Added

- **`generation` in the check `fleet` of `/health`** (`FleetHealth`): a word that is another one each time that
  a reorganisation or a restart takes transactions out of the shared mempool of a fleet. A client that reads
  the mempool in several requests compares it before and after, and knows whether some were missing meanwhile.
  It is `Nothing` for a store that does not say it. The documentation of `/health` has the steps.

### Changed

- **No `aeson`.** The JSON of every type is written and read with `Data.Bytewise.Json` of bytewise. The
  instances `ToJSON` and `FromJSON` are of its classes, and `Value`, `Encoding` and `Parser` are its types.
  The bytes written and the documents read are the same.
- **`unspentJsonList` writes a list of unspent outputs** with less work: outputs in a row of the same
  address share its text, and those of the same script share its hexadecimal text and tokens.
- **The database statistics and health are those of the sediment store.** `DbStats`, the answer
  of `/dbstats`, is now the state of the store's folder: `best` and `settled` (a `DbBlock`),
  `generation`, `layerSteps`, `layerBytes`, `keptSteps` and the `files` (a `DbFile` with a
  `DbFileKind`: array, slots, index or run), with the sums `dbFileBytes` and `dbDirectoryBytes`
  and the words `dbStatsText`. It has nothing of RocksDB any more: `DbFamilyStats`, `DbBlockCache`,
  `DbTotals`, `OpenFilesLimit`, `dbTotals`, `familyText`, `blockCacheText`, `totalsText` and the
  schemas `dbFamilyStatsJson`, `dbBlockCacheJson`, `dbTotalsJson` and `openFilesLimitJson` are gone;
  `dbFileKindJson`, `dbBlockJson` and `dbFileJson` are new. The check `database` of `/health`
  (`DatabaseDetail`, `DatabaseHealth`, `DatabaseWrites`, `databaseCheck`, `databaseHealthJson`
  and `databaseWritesJson`) is gone, as the store has no write stall to report. A client still
  reads the `/health` of a store before 4.0.0: its `database` check comes back as an
  `OtherDetail "database"`, with its data as sent, and counts in `ok` as before.
- **No `data-default` and no `string-conversions`.** The package depends on neither. The `Default`
  instances are gone, and plain values take their place: `defaultDeriveType`, `defaultBinfoTicker`,
  `defaultBinfoSymbol`, `defaultOffsetParam`, `defaultLimitsParam` and `defaultNoTx`, with the
  same fields. Text is converted with `Data.Text`, and bytes are read as text leniently
  (`decodeUtf8Lenient`) where they were before.
- **One binary encoding, the `Serial` class of `bytewise`.** The types of
  `Haskoin.Store.Data` have a `Serial` instance of `Data.Bytewise` and no longer a
  `Serialize`, `Binary` or `Serial` (of `bytes`) one, as in haskoin-core 5. It
  writes the bytes that the old `Serial` instance wrote, so the database of Store 2
  and the wire format do not change. The `binary`, `bytes` and `cereal`
  dependencies are gone; `bytewise` replaces them. Use `encodeSerial` and
  `decodeSerial` from `Haskoin.Util` for bytes.
- **One JSON encoder.** Every `ToJSON` instance is
  `toJSON = encodingToValue . toEncoding`, and `MarshalJSON` has only
  `marshalEncoding` (and `unmarshalValue`) as in haskoin-core 5. The fields
  of these types now come in the order of their `toEncoding`, where
  `toJSON` used to sort them by name: `DbStats` and `EventCommand`. JSON
  readers do not care for the order.
- The tests take `sha256` from haskoin-core instead of `crypton`.

### Removed

- `stack.yaml` and `flake.nix`: those of [jprupp/haskoin](https://github.com/jprupp/haskoin)
  build the package.
- The `Coin` instance of `Unspent` and `scriptInputKind`: haskoin-core no longer has
  coin selection (jprupp/haskoin-core#514).

## [1.0.0] - unreleased

Haskoin Client is the part of haskoin-core 4.0.0 that talks to Haskoin Store:
the modules `Haskoin.Store.*` and their specs, moved here as they were (the
history of the files is in haskoin-core). It was haskoin-store-data before
that. The module names do not change, and haskoin-core no longer depends on
this package. What differs from haskoin-core 4.0.0 is what the unreleased
haskoin-core 5.0.0 changed in these modules; it needs haskoin-core 5.

### Breaking changes

**Store types take their network as a type.** Every type of
`Haskoin.Store.Data` that holds an address, a transaction or a block takes
the network as a type parameter (`Balance n`, `Transaction n`,
`BinfoMultiAddr n`, ...), and its `ToJSON` and `FromJSON` instances need
`KnownNetwork n`. They replace the `MarshalJSON Network` instances, and the
list instances (`[BinfoBalance]`, `[BinfoTx]`, `[BinfoBlock]`) are gone:
aeson's list encoding writes the same JSON. `BinfoBalance`, `BinfoTx`,
`BinfoTxInput` and `BinfoTxOutput` keep a `MarshalJSON BinfoAddrForm`
instance: `binfoAddrForm` and `binfoAddressText` choose the CashAddr text or
the legacy one, as `cashaddr` of `/blockchain/multiaddr` does on Bitcoin
Cash. `toTransaction`, `toInput`, `toOutput` and `parseBinfoAddr` take no
network argument. The `Param` class of `Haskoin.Store.WebCommon` takes the
network as its first parameter, and the request types that hold addresses
(`GetAddrTxs n`, `PostTx n`, ...) take it too. The client is `StoreClient n`,
from `storeConfig @n url`: `StoreConfig` and `StoreClient` hold no network.

**The endpoints and codecs lost their `Network n` argument.** `KnownNetwork n`
gives the network, and a `proxy n` stands for it where `n` appears nowhere else
in the type, so a `Network n` or a `Proxy n` both do.

- The endpoints of `Haskoin.Store.Api.*`, the Blockchain.info and query
  endpoints included, take no argument (`getBlock @'Btc`): `getAddrTxs`,
  `getAddrBalance`, `getBlock`, `getBlocks`, `getTx`, `getTxs`, `postTx`,
  `getEvents`, `getBinfoMultiAddr`, `getBinfoBalance`, `Q.getAddressHash` and
  the rest. `getTxAfter`, `getXPub`, `getXPubTxs`, `getBlockRaw`,
  `getBinfoBlocksDay`, `binfoApi`, `queryApi`, `storeApi`, `storeOpenApi` and
  the codecs of a parameter whose type holds no network (`xPubCodec`,
  `deriveCodec`, `blockHashWithExample` and the like) take a `proxy n`.
- The JSON codecs of `Haskoin.Store.Api.Json` and `.Json.Binfo`
  (`blockDataJson`, `transactionJson`, ...) take no argument; so do
  `addressCodec`, `addressesCodec` and `binfoAddrsCodec`.
- The methods of `Param` take a `proxy n`: `encodeParam` and `parseParam`.
- `scriptTokens` takes a `proxy n`.

**Amounts and the fields of the transactions have types.** The amounts of the
store types (`Balance`, `Unspent`, `StoreInput`, `StoreOutput`, `Prev`,
`BlockData`, `Transaction`, `XPubSummary` and the unsigned amounts of the
Blockchain.info types) are a `Satoshi`, and `txDataFee` and `binfoHexValue`
take or give one. The signed amounts of the Blockchain.info types stay `Int64`.
The `locktime` and `sequence` of `Transaction`, `StoreInput`, `BinfoTx` and
`BinfoTxInput` are a `LockTime` and a `Sequence`; their bytes, JSON, `Show` and
`Read` forms are the number, as before, and the order of the store types is the
one they had. See the changelog of haskoin-core 5.0.0 for these types.
