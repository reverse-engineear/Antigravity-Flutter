# Build verification report

Two different things are verified here:

1. the **clone itself** builds and runs on Linux; and
2. the **pipeline** builds the projects it generates (covered in
   `E2E_TEST_RESULTS.md`; summarised at the end).

## 1. Clone build

Environment: Linux aarch64, Flutter 3.52.0-0.1.pre, Dart SDK from the same
checkout, `PUB_CACHE=/root/.pub-cache`, Impeller/OpenGLES on Xvfb.

```text
$ flutter build linux --debug
Building Linux application...
✓ Built build/linux/arm64/debug/bundle/antigravity_flutter
EXIT=0
```

Bundle contents (`build/linux/arm64/debug/bundle/`):

```text
antigravity_flutter        ELF executable
lib/libapp.so              Dart AOT snapshot
lib/libflutter_linux_gtk.so
data/icudtl.dat
data/flutter_assets/…
```

Committed as `754dda8` (hub shell) and `0bf0fac` (pipeline resilience). The
build is reproducible from a clean checkout with the same three environment
variables.

### Static analysis

`dart analyze` hangs for ten-plus minutes in this container (the analysis
server stalls, no output). It is therefore **not** claimed as passing. Compile
errors are caught by `flutter build linux --debug`, which is the check used for
every change in this session; it reported and rejected each intermediate
mistake (missing required parameter, duplicated named argument) until clean.

### Tests

```text
$ flutter test
```

```text
$ tail -2 /tmp/opencode/test2.log
+189: All tests passed!
EXIT=0
```

Result: **189 tests, 0 failures** (`/tmp/opencode/test2.log`). The suite covers the pipeline,
LLM transport and streaming, workspace filesystem and git, terminals, LSP, MCP
(OAuth + tools, JSON import and a live imported server), search, browser,
checkpoints, compaction, artifacts, automations, policy, projects, subagents and
the app smoke test.

The smoke test mounts `AntigravityApp` under a `ProviderScope` at 1600×1000. It
caught a real overflow in the sidebar row, which is why the "New Conversation"
label is now wrapped in `Flexible` with ellipsis.

### Runtime launch

```text
$ Xvfb :99 -screen 0 1440x900x24
$ DISPLAY=:99 ./build/linux/arm64/debug/bundle/antigravity_flutter
```

The window opens at 1440×900 (`linux/runner/my_application.cc`), the Impeller
backend initialises, and the Dart VM service starts:

```text
[IMPORTANT:flutter/shell/platform/embedder/embedder_surface_gl_impeller.cc(127)]
Using the Impeller rendering backend (OpenGLESSDF).
The Dart VM service is listening on http://127.0.0.1:42021/…
```

Screenshots captured from the running bundle with an X11 screenshot tool and
compared side by side with the real Antigravity desktop agent 2.41.1 (both at
1440×900):

| Surface | Clone capture | Reference |
| ------- | ------------- | --------- |
| Home / empty state | `/tmp/opencode/h_home.png` | `/tmp/opencode/agy_hub/01-home.png` |
| Automations | `/tmp/opencode/v_auto.png` | `/tmp/opencode/agy_hub/02-automations.png` |
| Settings (General) | `/tmp/opencode/x_settings.png` | `/tmp/opencode/agy_hub/03-settings.png` |
| Thread | `/tmp/opencode/aa_chat.png` | `/tmp/opencode/agy_hub/22-chat.png` |
| Right panel | `/tmp/opencode/ab_panel.png` | `/tmp/opencode/agy_hub/21-side-panel.png` |
| Composer “+” menu | `/tmp/opencode/w_plus.png` | `/tmp/opencode/agy_hub/14-composer-plus.png` |
| Model picker | `/tmp/opencode/w_model.png` | `/tmp/opencode/agy_hub/10-model-picker.png` |

`docs/screenshot.png` is the current home capture.

### Desktop runners

`linux/`, `macos/` and `windows/` runner projects are present and committed
(`b62c188`). Only the Linux runner was built and run in this environment;
macOS and Windows were not exercised.

## 2. Generated-project builds

| Scenario | Build command | Exit | Duration | Output |
| -------- | ------------- | ---- | -------- | ------ |
| React + Node | `npm run build` | 0 | 3.3 s | `dist/index.html`, `dist/assets/index-ClJ_D-_7.js` |
| Flutter | `flutter build linux --debug` | 0 | 42.9 s then 35.3 s after repair | `build/linux/arm64/debug/bundle/counter` |
| Python | `python -m py_compile wordcount.py` | 0 | 0.6 s | `__pycache__/wordcount.cpython-313.pyc` |
| Android | `gradle …` | 127 | 0.1 s | no toolchain in image; reported failed |

The Flutter scenario is the important one for the repair loop: the pipeline
built the app, its tests failed on a package-name mismatch, it rewrote
`pubspec.yaml`, rebuilt, and both commands then exited 0. See
`E2E_TEST_RESULTS.md` §3.

## Summary

| Claim | Status |
| ----- | ------ |
| Clone builds for Linux | **Verified** (`flutter build linux --debug`, exit 0) |
| Clone launches and renders at 1440×900 | **Verified** (Xvfb + screenshots + Impeller log) |
| Clone test suite | **Verified** (`flutter test`, 189 passed) |
| `dart analyze` clean | **Not verified** (analysis server stalls in this image) |
| macOS / Windows runners | **Implemented, not built** |
| Pipeline builds Node, Flutter, Python projects | **Verified** |
| Pipeline builds Android projects | **Blocked** by missing SDK/gradle |
