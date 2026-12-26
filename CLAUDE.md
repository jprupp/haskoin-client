# Instructions for Claude

The rules shared by all Haskoin packages (build and test, documentation, line
length, scripts) are in the `CLAUDE.md` of
[jprupp/haskoin](https://github.com/jprupp/haskoin). Here is only what is
particular to this package.

haskoin-core 5.0.0 is not released: `flake.nix` and `stack.yaml` name a commit of
its master. When it is on Hackage, they name the release, and `package.yaml`
bounds it `>= 5.0.0 && < 5.1`.

## Where this comes from

`Haskoin.Store.*` is what haskoin-core 4.0.0 held (and haskoin-store-data before it). haskoin-core no
longer depends on it, and this package depends on haskoin-core. The notes in `claude-notes/` came with it.

- `claude-notes/store-data.md`: Haskoin Store data formats and client (`Haskoin.Store.*`).
- `claude-notes/warpy.md`: the warpy codecs and client (`Haskoin.Store.Api.*`), the pins.
- `claude-notes/api-endpoints.md`: the OpenAPI documents of the endpoints, their examples and checks.

Read the file that a task names before any work on it. At the end of a task, change a note that the task
made wrong, and add one only for what took real effort to find out.
