# Haskoin Client

[![CI](https://github.com/jprupp/haskoin-client/actions/workflows/ci.yml/badge.svg)](https://github.com/jprupp/haskoin-client/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](https://github.com/jprupp/haskoin-client/blob/master/LICENSE)

Haskoin Client is what a Haskell program needs to talk to
[Haskoin Store](https://github.com/jprupp/haskoin-store), a server that indexes the chain of a node (Bitcoin
Core or Bitcoin Cash Node) and serves it over a REST API: the types that the server answers with, the
requests of its API, its endpoints as values of [warpy](https://github.com/jprupp/warpy), and an HTTP client.
It builds on [haskoin-core](https://github.com/jprupp/haskoin-core), where the keys, addresses, scripts and
transactions are, and it was part of that package up to version 4.0.0.

- [Changelog](CHANGELOG.md)
- [Report a bug](https://github.com/jprupp/haskoin-client/issues)

## What is in it

These modules are separate imports: `import Haskoin` does not bring them in.

| Module                         | Contents                                                       |
| ------------------------------ | -------------------------------------------------------------- |
| `Haskoin.Store.Data`           | The types of Haskoin Store and their JSON                      |
| `Haskoin.Store.WebCommon`      | The requests of the API, one type per endpoint                 |
| `Haskoin.Store.Api`            | The endpoints of the API as values of warpy                    |
| `Haskoin.Store.Api.Client`     | The client of the API over warpy                               |
| `Haskoin.Store.Api.Errors`     | The one error type of the API                                  |
| `Haskoin.Store.Api.Params`     | The parameters of the API as codecs                            |
| `Haskoin.Store.Api.Json`       | The JSON of the API as codecs with their schemas               |
| `Haskoin.Store.Api.Json.Binfo` | The same for the Blockchain.info compatible API                |
| `Haskoin.Store.Api.Docs`       | The words of the API's documentation, as values                |

The endpoints themselves are in `Haskoin.Store.Api.Addresses`, `.Blocks`, `.Transactions`, `.XPubs`, `.Mempool`,
`.Health` and `.Events`, one group each, and in `Haskoin.Store.Api.Binfo` for the Blockchain.info form. The header
of `Haskoin.Store.Api` lists them.

`Haskoin.Store.Data` holds the types that the server answers with (blocks, transactions, balances, unspent
outputs, extended public keys, health checks, events and the Blockchain.info compatible formats), with their
JSON. The types that the server keeps in its database also have a binary encoding, for the server's own use.
The endpoints are plain values: the server routes them, the client calls them and the OpenAPI file documents
them.

## Installation

Haskoin Client needs [haskoin-core](https://github.com/jprupp/haskoin-core) 5, which is not on Hackage yet.
Until it is, build both from [jprupp/haskoin](https://github.com/jprupp/haskoin), which has every package of the project
as a submodule, with the `stack.yaml` and the Nix flake that build them.
The build needs libsecp256k1 0.4.0 or later, as haskoin-core does (see its README for the compiler).

## Quick start

```haskell
import Haskoin
import Haskoin.Store.Api.Addresses (getAddrBalance)
import Haskoin.Store.Api.Client
import Haskoin.Store.WebCommon (GetAddrBalance (..))

-- the requests go to https://api.haskoin.com/btc/...
Right store <- newStoreClient (storeConfig @'Btc "https://api.haskoin.com/")
addr <- maybe (fail "not an address") pure (textToAddr @'Btc "bc1qcr8te4kr609gcawutmrza0j4xv80jy8z306fyu")
balance <- storeCall store getAddrBalance (GetAddrBalance addr)
```

The client appends the name of the network to the host, as in the layout of api.haskoin.com. `storeBatch` splits a
long list of addresses or transactions into several requests, `storeEach` and `storeStrict` read an answer that
comes in parts, and `storeEvents` calls a function with each new block and each transaction that enters or
leaves the mempool. A client may be set to recover from a busy store (`recovery`). The module header of
`Haskoin.Store.Api.Client` has the details, including a store on a Unix socket.

`GetHealth` reads `/health`, a `Health`: `h.ok`, whether the store is fit to serve, `h.degraded`, whether it is
fit but a check is degraded, `h.text` for people, and `h.checks`. The header of `Haskoin.Store.Data` has the
rules for clients. The JSON of the answers, for a client in another language, is in the OpenAPI file that a store
serves at `/openapi.json`. The file has the endpoints
of that store: one that runs with `--no-blockchain-info` leaves out those of Blockchain.info. `storeOpenApi` of
`Haskoin.Store.Api` makes the file, with or without them.

On Bitcoin Cash an output can hold tokens: `scriptTokens btc script` reads them from the script of a
`StoreOutput`, a `StoreInput` or an `Unspent`, and the token requests are `GetAddrTokens`, `GetTokenHolders`,
`GetTokenUnspent` and `GetTokenTxs`.

## Development

`haskell-dev build`, `haskell-dev test` and `haskell-dev docs` (from [jprupp/tools](https://github.com/jprupp/tools))
build, test and document the package in its Nix development shell. CI builds and tests it once with
Stack on Ubuntu. The tests need a validator of OpenAPI files: the flake builds it, and without Nix they run it in
Podman.

The `stack.yaml` and the Nix flake that build this package are in
[jprupp/haskoin](https://github.com/jprupp/haskoin), which has every package of the
project as a submodule, this one in `repos/haskoin-client`. In a clone of it:

```sh
stack test haskoin-client                                       # build and test with Stack
nix build '.?submodules=1#haskoin-client'                       # the library
nix build '.?submodules=1#checks.x86_64-linux.haskoin-client'   # the same, with its tests run in Nix's sandbox
nix develop '.?submodules=1#haskoin-client'                     # a shell with GHC and the dependencies
```

## License

Haskoin Client is released under the MIT license, as haskoin-core is.
