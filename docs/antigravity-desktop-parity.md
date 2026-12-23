# Antigravity Desktop (2.42.0) -> Flutter parity audit

Reference installed app: `C:\Users\Dev\AppData\Local\Programs\antigravity\Antigravity.exe`
(Electron desktop app, product version 2.42.0; not Antigravity IDE).
Inspected live with the Windows-MCP computer-use server and by reading the
served renderer bundle (`hub_main.js` / `hub_i18n_en.json`) for its UI strings.

## Screens captured from the real app

| Screenshot                    | Surface                   | What it shows                                                                                                                                                                      |
|-------------------------------|---------------------------|------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| `01-home.png`                 | Hub home                  | Full-width frameless chrome, logo menu, sidebar toggle, back/forward, search, update pill, panel controls, window controls; 256 px sidebar; starfield; greeting; two-tier composer |
| `02-settings.png`             | Settings > General        | Overlay settings panel, category rail, layout cards, permission presets, composer defaults                                                                                         |
| `03-settings-application.png` | Settings > Shortcuts      | Searchable shortcut list with per-row recorder/edit/delete                                                                                                                         |
| `04-settings-application.png` | Settings > Application    | Prevent sleep, menu bar, remote control, notifications, WSL, version                                                                                                               |
| `05-settings-appearance.png`  | Settings > Appearance     | Theme, contrast, fonts, seasonal touches, custom theme colours                                                                                                                     |
| `07-settings-models.png`      | Settings > Models & Usage | Plan/quota, API key, model quota                                                                                                                                                   |
| `08-settings-browser.png`     | Settings > Browser        | Built-in browser links, downloads, browsing data, actuation rules                                                                                                                  |
| `10-logo-menu.png`            | Logo menu                 | File >, Zoom >, Version 2.42.0, Check for Updates                                                                                                                                  |
| `11-overflow-menu.png`        | Auxiliary pane            | Search/URL pill, Open File, Browser, Plugins                                                                                                                                       |
| `12-right-plugins.png`        | Plugins submenu           | Plugins, Swarm                                                                                                                                                                     |
| `13-open-file-dialog.png`     | Open File                 | Native file-open flow from the auxiliary pane                                                                                                                                      |
| `14-conversation.png`         | Conversation view         | Project / conversation breadcrumb, markdown reply, inline code, file-changes card, message actions, compact composer                                                               |
| `15-conversation-files.png`   | Expanded file changes     | Per-file rows with language icon, name and parent path                                                                                                                             |
| `16-file-open-diff.png`       | File in auxiliary pane    | Tab strip, Preview/Raw toggle, file actions, rendered preview beside conversation                                                                                                  |

Additional live-reference captures in `G:\win-temp\opencode\`:
`ref-newconv.png`, `ref-rightpane.png`, `ref-turbo-menu.png`,
`real-logomenu.png`, `real-statusmenu.png`, `real-groupby.png`,
`real-sortmenu.png`, `real-kebab.png`, `real-hover-doc.png`,
`ref-conv.png`.

## Implemented parity batches

### Window chrome and top bar

- Native frameless Win32 window with custom drag, edge/corner resize,
  double-click maximize and minimize/maximize/close controls
  (`windows/runner/win32_window.cpp`, `flutter_window.*`,
  `lib/core/services/window_chrome.dart`).
- Single 46 px chrome bar spanning the full width with accent logo mark menu,
  sidebar toggle, back/forward, search, left-aligned breadcrumb, update pill,
  browser tabs, streaming token-speed badge, conversation actions menu,
  overview-panel toggle, side-panel toggle and window controls.
- Logo menu: `File >`, `Zoom >`, divider, `Version 2.42.0`,
  `Check for Updates`.
- Top-bar/breadcrumb menus use compact 28 px rows and the real dark palette.

### Palette and home

- Palette sampled from 2.42.0: canvas `#070708`, chrome/sidebar `#111114`,
  card `#131317`, input `#15151A`, selected `#1F1F24`, accent `#2F71E3`,
  muted text `#80808A`.
- Home greeting: 68 px mark, tuned spacing/typography/position; starfield
  painter (`Random(2420)`, 46 stars, lower band, front-low opacity).
- Two-tier home composer: `This Computer` + project folder chip header, inner
  input box, model chip with sparkle, context-usage ring (hidden when narrow),
  permission chip + popup menu (Local Permissions header, Request Review,
  Default, Auto, Turbo, `From settings`, host info), plus button, white send
  button with waveform/arrow/stop animated switcher.
- Compact conversation composer keeps the top-edge highlight and hides the
  project row.

### Sidebar

- New Conversation pill with hover/press animation and `Ctrl+N` chip,
  Automations and Plugins rows, Settings pinned at the bottom.
- Default grouping is status/flat `Idle` list, matching 2.42.0's
  `projectsGroupBy: "status"`.
- Hover-revealed header chevron, add-conversation icon and view menu
  (Group By, Sort By, Archived Only switch, Advanced).
- Row hover actions (rename/fork/3-dot), unread/pin/archive indicators,
  relative time, six-visible-row collapse with `Show N More`.
- `Group By > Project` mode retains project header, project rows and project
  actions menu (`Open Project`, `Rename...`, `Remove Project`).

### Conversation actions menu

- Matches the real desktop kebab ordering: Rename, Pin/Unpin, Mark
  Read/Unread, Archive/Unarchive, divider, Split >, divider, Copy >,
  Fork >, divider, Plugins >, divider, Delete.
- Split/Copy/Fork retain all existing submenu actions.

### Auxiliary right pane

- Opens at the real ~67% width with max 580 px centred content, auto-focused
  radius-16 search/URL pill with accent border + glow.
- Overview rows Open File, Browser, Side Question, Plugins >.
- Sections Artifacts N, Background Tasks N (+ See all), Uploads N with real
  row heights and empty-state copy.
- Right-click context menu to open Review changes / Workspace files /
  Terminal / Browser / Plugins / Close panel (existing tabs preserved).
- In-pane file tabs with `+` picker, close buttons, Preview/Raw toggle and
  markdown/code/image rendering; file changes and attachments open as tabs.
- Existing Review, Terminal, Browser and Plugins panes remain available.

### Networking / model streaming

- `OpenAiClient.stream` now maps `delta.reasoning_content` /
  `delta.reasoning` to `LlmThinking` events in addition to `content`.
- FreeAI remains the default endpoint (`https://www.freeai.com/api/v1`,
  `auto/coding:free`), with the API key stored only in the DPAPI vault.

## Additional parity work

- **Direct main-shell startup**: onboarding and telemetry-consent screens are bypassed in
  `main.dart`; the app always opens in `HubShell`.
- **Typography**: default UI font size is now **14px** (matching Antigravity's Appearance
  default) with the scaled baseline used for all hub/editor text; existing saved settings
  were migrated to 14px.
- **Output links**: bare URLs, markdown links, Windows/UNC/relative file paths and inline
  code paths are linkified outside fenced code. Text/code/image files open in the right
  file viewer; binary files reveal in File Explorer; folders open in Explorer; URLs open
  in the default browser.
- **OpenCode-style changed-files summary**: per-turn header with changed-file count,
  green/red totals, `Show all`/`Show less`, rounded file list with type icons, per-file
  addition/deletion counts, file actions menu, inline diff preview, and click-to-open.
  New files ignore the synthetic blank pre-image line; overwritten/edited files report
  both removals and additions.
- **Right sidebar auto-close**: closing the last open file tab closes the auxiliary panel.
- **Conversation scrollbar**: scrollbar moved to the far right edge of the content panel,
  with top/bottom arrow buttons that scroll 150 px per click and dim at the ends.
- **Notifications**: fixed duplicate completion sounds on Windows; the toast is the single
  system chime and respects the notification-sound setting.

## Verification

- `flutter analyze --no-pub`: no issues.
- `flutter test --no-pub`: 769 passed, 23 host-adaptive skipped.
- Goldens refreshed for the intentional UI changes (`golden_hub_test.dart`).
- Release Windows build refreshed from this tree and verified live for link opening,
  changed-files summary, pointer placement, and the Todo app creation run.

## Remaining work

- [ ] Settings deep parity: Projects tab, installed-plugin sections (`apps`,
  `GitToken`, `antigravity-patcher`), Show All / Not in Project /
  Conversations / Give Feedback rows, Appearance seasonal touches and custom
  colour hex fields, Application Remote Control / WSL rows, General voice /
  dictation / new-conversation defaults.
- [ ] Staging / new-project onboarding flows and any remaining icons whose
  exact real-app behaviour has not yet been exercised live.
- [ ] Side Question semantics inside the right pane beyond seeding the
  composer.
- [ ] Continue live side-by-side screenshot passes as new real-app states are
  available; the host skips 23 adaptive tests because `make`, `openssl`, `sh`
  and `go` are absent.

Note: this was a multi-pass parity effort. Existing clone features (token
speed badge, Review/Terminal/Browser/Files/Plugins tabs, project grouping,
settings, tests) were preserved while matching the 2.42.0 surface.
