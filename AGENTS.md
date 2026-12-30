# haskoin-client

The data types, endpoint definitions and client of Haskoin Store.

haskoin-core 5.0.0 is not released: this package is built with the one beside it in jprupp/haskoin. When it is on
Hackage, `package.yaml` bounds it `>= 5.0.0 && < 5.1`.

`Haskoin.Store.*` is what haskoin-core 4.0.0 held (and haskoin-store-data before it). haskoin-core no
longer depends on it, and this package depends on haskoin-core.

What is known about the code is in [claude-notes](claude-notes/README.md): read its index first.

Use [Haskoin's rules](../../AGENTS.md) and [skills](../../.agents/skills) in the umbrella checkout.
Standalone: [rules](https://github.com/jprupp/haskoin/blob/master/AGENTS.md) and
[skills](https://github.com/jprupp/haskoin/tree/master/.agents/skills).
