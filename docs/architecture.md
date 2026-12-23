# Architecture and migration plan

## Current state

The UI and feature surface live in `lib/features/**`; reusable capabilities live
in `lib/core/services/**`; the existing agent engine is `AppState` in
`lib/core/state/app_state.dart` (ChangeNotifier, exposed through
`ChangeNotifierProvider` in `providers.dart`). That engine is the monolith to
split progressively — new work must not add more responsibilities to it.

## Layering (new code)

```
lib/
  core/
    backend/                 Native Rust sidecar boundary
      backend_models.dart    Freezed contracts + immutable UI/controller state
      rust_backend_client.dart  JSON-RPC process transport (AgentBackend)
      backend_providers.dart Riverpod providers + Notifier controllers
    services/                Pure domain/infrastructure services (Dart)
    state/                   Legacy AppState + Riverpod selectors
  features/
    hub/                     Presentation widgets
```

- **Models:** Freezed immutable data classes with JSON codecs.
- **Transport:** `AgentBackend` interface; `RustBackendClient` launches the
  sidecar, correlates JSON-RPC ids, times out requests, captures stderr, and
  fails pending calls if the process exits.
- **State:** Riverpod `Notifier` controllers own async lifecycle and expose
  Freezed state (`BackendStatus`, `WorkspaceSearchState`). Widgets only render
  state and call controller methods.
- **Tests:** fake `AgentBackend` for controller tests; real sidecar test starts
  the compiled Rust binary against a temporary workspace. Rust unit tests cover
  path confinement, file ops, search, diff and shell timeout.

## Rust sidecar

`backend/` implements workspace-safe filesystem operations, search and command
execution. Build with `tool/build_rust_backend.ps1 -CopyToBuild`; the client
also discovers `backend/target/{release,debug}/antigravity_backend(.exe)` during
development. Settings → Application → Runtime shows the live sidecar status.

## Next migration phases

1. Move remaining local workspace operations in `WorkspaceFs` onto the Rust
   sidecar (streaming command events, PTY sessions, file watching).
2. Extract agent-run state from `AppState` into Freezed run/session models and
   Riverpod controllers (turn lifecycle, tool approval, token speed, context).
3. Move agent loop, provider clients and checkpoint store into the Rust backend;
   keep Dart as a typed presentation/client layer.
4. Split settings persistence into immutable Freezed sections with migration
   tests, and add controller-level tests for each feature.
