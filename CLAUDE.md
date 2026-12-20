# Instructions for Claude

## Build and test

- Build: `haskell-dev build`; all tests: `haskell-dev test`; one spec: `haskell-dev test DataSpec`
  (`--match "/Haskoin.Store.Data/..."` narrows it); documentation: `haskell-dev docs`.
- `haskell-dev` is a script of [jprupp/tools](https://github.com/jprupp/tools), not a file of this
  repository; its settings for this package are in `haskell-dev.toml`. It runs Cabal in the flake's
  development shell, in `dist-haskell-dev-nix*`: a new module must be in git (`git add -N`) first, and
  `hpack` writes `haskoin-client.cabal` again in the Nix shell (the file is tracked).
- No Cabal or Stack tests: validate with one pass of `haskell-dev test` and `haskell-dev docs`.
- **Temporary:** haskoin-core 5.0.0 is not released. `flake.nix` takes it from the branch `haskoin-client`
  of jprupp/haskoin-core, and `stack.yaml` from a commit of that branch (82c27ab0). `flake.lock` has no
  haskoin-core entry until the branch is pushed: then run `nix flake lock`, and move the commit of
  `stack.yaml` to the branch's head. `package.yaml` bounds it `>= 4.0.0 && < 5.1`. When it is on Hackage:
  the tag `v5.0.0`, `haskoin-core-5.0.0` and `>= 5.0.0 && < 5.1`.

## Where this comes from

`Haskoin.Store.*` is what haskoin-core 4.0.0 held (and haskoin-store-data before it). haskoin-core no
longer depends on it, and this package depends on haskoin-core. The notes in `claude-notes/` came with it.

- `claude-notes/store-data.md`: Haskoin Store data formats and client (`Haskoin.Store.*`).
- `claude-notes/warpy.md`: the warpy codecs and client (`Haskoin.Store.Api.*`), the pins.
- `claude-notes/api-endpoints.md`: the OpenAPI documents of the endpoints, their examples and checks.

Read the file that a task names before any work on it. At the end of a task, change a note that the task
made wrong, and add one only for what took real effort to find out.

## Documentation goes with every change

A change is not finished until the documentation it affects is updated, in the same commit: `README.md`
(examples must still compile; version numbers must name the current release), `CHANGELOG.md` (under
Unreleased, Keep a Changelog format) and the Haddock of `src` (every new declaration gets one, and comments
that the change made wrong are fixed). If a change needs no documentation update, say so and why.

Write for a human reader: start with what a thing is for, then how to use it; plain words, short sentences.
`haskell-dev docs` must build with no warning about broken markup.

## Line length

Every line of code, in Haskell, YAML, cabal, workflows, scripts and documentation examples, is under 120
columns. Split long strings with `unwords [...]`, `unlines [...]` or string gaps; split long constants into
equal pieces. Leave a line long only where a tool needs it so (a URL, a lock file). List the long lines with
`git ls-files '*.hs' '*.yaml' '*.cabal' '*.md' | xargs grep -n '.\{120,\}'`.

## Scripts

Put multi-line scripts in their own files (under `scripts/`), not inside workflows. If one must stay
embedded, put one command per line.
