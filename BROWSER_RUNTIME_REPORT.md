# Browser Runtime Report

- Version: 0.10.0
- Scope: the in-app browser that agent tools and the Browser panel drive.
- Hard constraint honoured: there is **no** embedded webview and no Electron. The
  app launches a real Chromium-family binary as a child process and speaks the
  Chrome DevTools Protocol (CDP) to it over a loopback WebSocket. The panel paints
  PNG screenshots returned by CDP; it does not host a browser engine.
- Method: source review, `test/browser_test.dart` (10 tests over a scripted CDP
  transport), a full-suite run, and direct runtime probes with real Chromium
  binaries available on this host.

## Implemented

**Discovery.** `findBrowserExecutable` checks an explicit setting, then
`ANTIGRAVITY_BROWSER`, then `CHROME_PATH`, then the standard install paths per
platform (macOS Chrome/Chromium/Edge, Linux `/usr/bin/google-chrome*`,
`/usr/bin/chromium*`, `/snap/bin/chromium`, Windows Program Files locations),
then a `PATH` lookup.

**Launch.** `BrowserSession.launch` starts the binary with:
`--remote-debugging-port=0` (kernel-assigned port, parsed from the
`DevTools listening on ws://…` line), a fresh temp `--user-data-dir`,
`--no-first-run`, `--no-default-browser-check`, `--disable-background-networking`,
`--disable-sync`, `--disable-default-apps`, `--disable-extensions`,
`--window-size=WxH`, `about:blank`, and `--headless=new` + `--hide-scrollbars` +
`--mute-audio` when headless. Running as root on Linux adds `--no-sandbox`
because Chrome aborts otherwise; `ANTIGRAVITY_BROWSER_NO_SANDBOX=1` forces it.

**Attach.** Creates a target, attaches flattened (`Target.attachToTarget`), and
enables `Page`, `Runtime`, `Log` and `DOM`, plus `Network` for the request feed.
Browser-level commands use a separate send path because they must not carry a
flattened session id.

**Tool surface** (`AppState._browserTool`): `browser_open`, `browser_snapshot`,
`browser_click`, `browser_type` (optional Enter), `browser_press`,
`browser_eval`, `browser_screenshot`, `browser_console`, `browser_wait`,
`browser_scroll`, `browser_hover`, `browser_select`, `browser_network`,
`browser_tabs`, `browser_new_tab`, `browser_select_tab`, `browser_close_tab`,
`browser_downloads`, `browser_upload`.

**Real input, not DOM shortcuts, where it matters.** `click` resolves the element,
scrolls it into view, and dispatches `Input.dispatchMouseEvent` press and release
at its centre; `typeText` inserts text and optionally presses Enter;
`uploadFiles` uses `DOM.setFileInputFiles` after checking each path exists.
`snapshot` returns a bounded, readable outline; `screenshot` writes a PNG to
`<workspace>/.antigravity/artifacts/<timestamp>-<label>.png` with the label
sanitised, or returns a `data:` URL when there is no workspace.

**Feeds.** Console entries (including uncaught errors), network requests with
status/size, and downloads (`Browser.setDownloadBehavior`) are collected as CDP
events and summarised for the model.

**Panel.** `lib/features/browser/browser_panel.dart` shows the live screenshot,
address bar, tabs, downloads and errors; clicks are mapped from panel
coordinates to viewport coordinates. It is a screenshot view of the external
browser, which is what keeps the clone free of an embedded webview.

**Failure reporting (added in this pass).** A Chromium that prints its DevTools
line and then dies previously surfaced a raw `HttpException` from the WebSocket
handshake. `launch` now catches it, reads the child's exit code, cleans up the
temp profile, and throws a `BrowserException` that names the exit code and points
at `tool/browser_probe.dart`.

**Host diagnostic.** `tool/browser_probe.dart` launches the configured browser,
navigates to a `data:` URL, evaluates text, captures a screenshot and exits 0
only when the page really rendered. It exists so "the browser works on this
machine" is measured, not assumed.

## Automated-test verified

`test/browser_test.dart` — 10 tests, all passing, over `FakeCdp`, a scripted
transport that records commands and replays replies/events in browser order:

| Test | What it proves |
| --- | --- |
| parseDevToolsUrl extracts the browser websocket | the launch line is parsed, junk returns null |
| attach creates a tab, attaches flattened and enables domains | the attach handshake and domain list |
| navigate waits for the page load event | navigation resolves on `Page.loadEventFired` |
| snapshot returns the evaluate result | outline path |
| click dispatches a real mouse press and release at the center | two `Input.dispatchMouseEvent` calls with matching coordinates |
| click fails when the selector matches nothing | no silent no-op |
| type inserts text and presses Enter when submit is set | key events for text and Enter |
| screenshot writes a png artifact into the workspace | the file exists at the artifact path with PNG bytes |
| console events are collected, including uncaught errors | the console feed |
| DevTools errors surface as BrowserException | CDP `error` replies are not swallowed |

The full suite (253 tests) passes with the browser service unchanged apart from
the new failure path.

## Runtime verified (negative result on this host)

This container has no system Chromium (`/usr/bin/chromium*` and
`google-chrome*` are absent), so `findBrowserExecutable` returns null for the
packaged app unless one is configured. The Playwright Chromium 1259 binaries that
are present were used for direct probes.

1. **`--dump-dom about:blank`** —
   `/root/.cache/ms-playwright/chromium-1259/chrome-linux-arm64/chrome`
   exits **133** (SIGTRAP) after logging D-Bus/udev warnings.
2. **`chrome-headless-shell`** — same, exit **133**.
3. **`--no-zygote --single-process --disable-features=VizDisplayCompositor`** —
   same, exit **133**.
4. **Through the app's own code** (`dart run tool/browser_probe.dart <chrome>`):

```
executable: /root/.cache/ms-playwright/chromium-1259/chrome-linux-arm64/chrome
FAIL: The browser opened a DevTools port but closed it before the connection
completed (exit code -5). It started and then terminated; run
"dart run tool/browser_probe.dart" with this executable to see the full
diagnosis.
```

Exit code `-5` is SIGTRAP: the browser reached the point of printing its
`DevTools listening on ws://127.0.0.1:<port>/…` URL, then the process was killed
by the kernel/loader before serving a WebSocket upgrade. This is a host
limitation (the same binary traps outside the app, with no sandbox flags), not a
protocol bug in the app.

What this does verify: the launch argument vector, the DevTools-line parser, the
temp profile creation and cleanup, the WebSocket connect path, and the new
error message all execute against a real Chromium binary. What it does not
verify is a rendered page.

**Packaged app.** The 0.10.0 release binary starts and runs with the browser
service present and does not crash when the browser is unavailable; no
unhandled exception appeared on a 14 s launch. The panel's own buttons were not
clicked (no input injection in this environment).

## Remaining limitations

1. **No successful rendering has been observed in this environment.** Page load,
   DOM snapshot, click and screenshot are verified against the CDP protocol with
   a fake transport, and by code review, but not against a live rendered page
   here. This is the single largest unverified area of the browser feature.
2. **The host fails all Chromium binaries with SIGTRAP.** Until a host is found
   where `tool/browser_probe.dart` prints `PASS`, do not advertise the browser as
   runtime-verified on Linux (and it is entirely unverified on macOS/Windows).
3. **The OS-level Chromium sandbox is disabled when running as root**
   (`--no-sandbox`). The page therefore runs with the browser's sandbox off; the
   app-level command sandbox does not apply to it. Do not run untrusted pages as
   root.
4. **The browser is outside `CommandPolicy`.** `browser_eval` executes arbitrary
   JavaScript in the page, `browser_upload` attaches local files, and
   `browser_download` writes into the temp profile. These are agent tools and are
   not classified as destructive; the approval gate covers shell commands, not
   page actions. A malicious page plus `browser_eval` is a real capability.
5. **Sessions are ephemeral.** The profile is a temp directory deleted on close,
   so cookies, logins and local storage do not survive a session; there is no
   "use my real profile" mode.
6. **`browser_upload` paths are not confined to the workspace** — any path that
   exists is accepted. That is intentional for attaching user files, but it means
   the tool can read a file the model could not otherwise reach through the
   workspace tools.
7. **No proxy/auth configuration.** Chrome's own flags are not exposed; a
   corporate proxy or client certificate cannot be configured from the app.
8. **Headful mode is untested** (this environment is headless only).
9. **The viewer is a screenshot loop.** Animation/video in the panel is sampled
   frames; input mapping assumes CSS pixels equal device pixels.
