# Antigravity Backend (Rust sidecar)

`antigravity_backend` is the native sidecar for the Flutter Antigravity client.
It speaks newline-delimited JSON-RPC 2.0 over stdin/stdout and keeps all
workspace paths inside a resolved root (including symlink escape checks).

## Build

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tool/build_rust_backend.ps1
```

The script uses `G:\android-setup\rust` (`RUSTUP_HOME` / `CARGO_HOME`) when
present, otherwise the Rust toolchain on `PATH`. Add `-CopyToBuild` to place
`antigravity_backend.exe` next to the Flutter Windows runner binaries.

## Protocol

Request:

```json
{"jsonrpc":"2.0","id":1,"method":"fs.search","params":{"root":"G:\\repo","query":"TODO"}}
```

Response:

```json
{"jsonrpc":"2.0","id":1,"result":{"matches":[{"path":"lib/a.dart","line":3,"column":2,"preview":"// TODO"}],"count":1,"truncated":false}}
```

| Method              | Purpose                                                   |
|---------------------|-----------------------------------------------------------|
| `backend.info`      | Version, protocol, platform, supported methods            |
| `workspace.resolve` | Resolve and confine a path to a workspace root            |
| `fs.read`           | Read text or detect binary files, optional byte limits    |
| `fs.write`          | Create parent folders and write files inside the root     |
| `fs.edit`           | Replace first/all matches and return a unified diff       |
| `fs.list`           | Directory listing with folders first and a result limit   |
| `fs.search`         | Regex/literal search with include globs and ignored dirs  |
| `shell.run`         | Run a command with captured output, timeout and tree kill |

Errors use standard JSON-RPC codes plus `data.kind`
(`outside_workspace`, `not_found`, `invalid_params`, `io_error`, …).

## Tests

```powershell
$env:RUSTUP_HOME = 'G:\android-setup\rust\rustup'
$env:CARGO_HOME = 'G:\android-setup\rust\cargo'
G:\android-setup\rust\cargo\bin\cargo.exe test --manifest-path backend\Cargo.toml
```
