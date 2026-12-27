# The store's API on warpy

The codecs (`Haskoin.Store.Api.Params`, `Haskoin.Store.Api.Json`, `Haskoin.Store.Api.Json.Binfo`), the client
(`Haskoin.Store.Api.Client`), their specs (`test/Haskoin/Store/Api/`) and the dependency on warpy.
The OpenAPI documents are in `api-endpoints.md`.

## The dependency

- jprupp/haskoin builds this package against warpy and haskoin-core as they are beside it in `repos/`: a change of
  several is tried at once. Merge theirs first, since CI builds with the newest `master` of each.

## Parameters

- `ParamsSpec` checks each codec against the `Param` class of `WebCommon.hs`:
  a codec reads what `parseParam net . T.splitOn ","` reads, and renders the
  pieces of `encodeParam` joined with commas. So an empty list goes out as
  `""` and is refused: a round trip of a list must go through the joined
  text, not `encodeParam >>= parseParam`.
- Where `encodeParam` is `Nothing` a codec's `refuse` gives the reason, and
  `render` must still be total. `commaList` also refuses `[]`, which
  `encodeParam` writes as `""`: `renders` of `ParamsSpec.hs` allows that.

## JSON

- The data of a check of `/health` is warpy's `openObject`: a newer store adds fields.
- `matching` stops the program on a schema with a charset (`decimalString`,
  `hexString`): give a pattern to `string` and say the digits in it.
- Integer schemas take exact type bounds (`boundedSchema Word64`, with
  `RequiredTypeArguments`): warpy writes the OpenAPI format only for them.
- `codecLaws` and `codecMarshalLaws` of `test/Haskoin/Store/Laws.hs` check a
  codec: `conforms`, and the bytes against the store's encoder.
- `test/Haskoin/Store/JsonRecordSpec.hs` holds the JSON of every type to the
  bytes recorded in `test/data/json-written.txt` and `json-read.txt`. A new
  type or field goes in `JsonCases.hs`; the header of the spec says how the
  files are made again.

## Clients

- `test/Haskoin/Store/Api/ClientSpec.hs` serves every endpoint with
  warpy-server on a Unix socket under `/bch` (`underNetwork` drops the
  segment): two cases of one endpoint fail `application` as "two routes have
  the method and path". Warp needs the threaded runtime: the suite has
  `-threaded`, without which every call is "Connection reset by peer".
- A 429 or a `ServerBusy` from the test server: a handler can throw only an
  `Except` (`caught` of `storeErrors`), so wrap the application instead, as
  `busyFirst` of `ClientSpec` does through `withServerOf`.
- `storeEvents` stopping early: the server may have closed already, and
  `close` throws "Broken pipe"; it is caught there, not a failure.

## Tests

- "pokeSockAddr: path is too long" in the specs of the client: its Unix
  sockets live in `TMPDIR`, under 108 bytes in all.
  Keep `TMPDIR` to about 25 characters; a symlink does not help, since
  `withSystemTempDirectory` resolves it.
- `haskell-dev test` refuses `--qc-max-success`. For more cases, build, then
  run the built `spec` of the Nix shell's `dist-haskell-dev-nix*` folder with
  `--match "/Haskoin.Store.Api" --qc-max-success=2000`.
