# haskoin-client

The data types, endpoint definitions and client of Haskoin Store.

haskoin-core 5.0.0 is not released: this package is built with the one beside it in jprupp/haskoin. When it is on
Hackage, `package.yaml` bounds it `>= 5.0.0 && < 5.1`.

## Where this comes from

`Haskoin.Store.*` is what haskoin-core 4.0.0 held (and haskoin-store-data before it). haskoin-core no
longer depends on it, and this package depends on haskoin-core.

What is known about the code is in [claude-notes](claude-notes/README.md): read its index first.

The project's rules are in the
[AGENTS.md of jprupp/haskoin](https://github.com/jprupp/haskoin/blob/master/AGENTS.md)
(`../../AGENTS.md` in a checkout of it). Its [skills](https://github.com/jprupp/haskoin/tree/master/.agents/skills), in
`../../.agents/skills`, hold the workflows and their rules: `feature` for any change, `run-tests` for tests,
`merge-feature` for master, `release` for Hackage.
