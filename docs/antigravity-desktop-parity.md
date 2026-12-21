# Antigravity Desktop (2.41.1) → Flutter parity audit

Reference installed app: `C:\Users\Dev\AppData\Local\Programs\antigravity\Antigravity.exe`
(Electron desktop app, product version 2.41.1; not Antigravity IDE).
Inspected live with the Windows-MCP computer-use server (screenshots/clicks in
`docs/antigravity-desktop-parity/`) and by reading the served renderer bundle
for its UI string catalog.

## Screens captured from the real app

| Screenshot                      | Surface                       | What it shows                                                                                                                                                                            |
|---------------------------------|-------------------------------|------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| `01-home.png`                   | Hub home                      | Full-width 40 px chrome, logo menu, sidebar toggle, back/forward, search, update pill, 3-dot/panel button, window controls; 256 px sidebar; starfield; greeting; two-tier composer       |
| `02-settings.png`               | Settings → General            | Overlay settings panel with category rail + search; Interface Layout cards (Knowledge Work / Software Engineering), Global Permissions preset, Input Box (Queued messages, Send message) |
| `03-settings-application.png`   | Settings → Shortcuts          | Searchable shortcut list with per-row recorder/edit/delete                                                                                                                               |
| `04-settings-application.png`   | Settings → Application        | Prevent sleep, Keep in menu bar, Remote Control, notification system preferences, WSL section, version                                                                                   |
| `05-settings-appearance.png`    | Settings → Appearance         | Theme segmented control, Contrast, Font, Font size, Seasonal touches, Dark/Light theme presets + custom colours                                                                          |
| `06-settings-notifications.png` | Settings → Notifications      | Enable notifications for agent, sounds, volume slider                                                                                                                                    |
| `07-settings-models.png`        | Settings → Models & Usage     | Plan/quota, Gemini API key, model quota                                                                                                                                                  |
| `08-settings-browser.png`       | Settings → Browser            | Built-in browser: Open links in, download location, browsing data Manage/Clear, browser subagent actuation rules                                                                         |
| `10-logo-menu.png`              | Logo menu                     | File, Zoom submenus, Version 2.41.1, Check for Updates                                                                                                                                   |
| `11-overflow-menu.png`          | Auxiliary pane (closed state) | Sidebar toggle opens right pane: URL/search field, Open File, Browser, Plugins submenu                                                                                                   |
| `12-right-plugins.png`          | Plugins submenu               | Plugins list (Plugins, Swarm)                                                                                                                                                            |
| `13-open-file-dialog.png`       | Open File action              | Native file-open flow from the auxiliary pane                                                                                                                                            |
| `14-conversation.png`           | Conversation view             | Breadcrumb `project / conversation`; markdown reply; inline code; collapsed file-changes card; message actions; compact composer without project row                                     |
| `15-conversation-files.png`     | Expanded file changes         | Per-file rows with language icon, file name and parent path                                                                                                                              |
| `16-file-open-diff.png`         | File in aux pane              | Tab strip (`README.md` + close + `+`), Preview/Raw toggle, file actions, rendered Markdown preview beside conversation                                                                   |

## Confirmed differences vs. the Flutter clone (initial pass)

1. **Top chrome** — real app uses a single full-width 40 px top bar above both
   sidebar and content: logo menu, sidebar toggle, back/forward, conversation
   search, update pill, layout/panel controls. The clone previously rendered its
   title bar inside the content column and had no logo menu/back/forward/search.
2. **Sidebar** — real sidebar has no separate app-title header under the top bar;
   New Conversation shows its `Ctrl+N` hint; sessions are grouped under **Idle**
   with sort/new icons; only six sessions show until **Show N More**; rows show
   relative time.
3. **Composer** — home composer has a project chip with a cube icon, sparkle icon
   inside the input, model chip with sparkle icon, and on the right a `Turbo`
   permission/mode dropdown plus voice/send circle. Conversation composer hides
   the project chip row. Clone needed the project-path Windows fix and the
   matching icons/layout.
4. **Auxiliary right pane** — real app opens with URL/search plus Open File,
   Browser and Plugins; Plugins expands to a plugin list. File rows/attachments
   open as tabs in this pane with Preview/Raw modes and a file action toolbar,
   while the conversation remains visible on the left. Clone has a side panel
   with Review/Open File/Terminal/Browser/Plugins but lacks the file-tab surface
   and Markdown/raw preview toolbar parity.
5. **Settings** — real sidebar includes General, Application, Appearance,
   Shortcuts, Notifications, Models, Browser, Projects, installed app/plugin
   sections (`apps`, `GitToken`, `antigravity-patcher`), Show All, Not in Project,
   Conversations, Give Feedback. Clone has a static 9-tab list and no Projects /
   installed-plugin sections. Real Appearance also has Seasonal touches and
   custom dark/light colour hex fields; real Application has Remote Control and
   WSL; real General has permission presets/voice/dictation/new-conversation
   default rows.
6. **Greeting / home state** — real greeting cycles (`Welcome back...`,
   `Good to see you...`, `Hey ... what should we build today?`) and project chip
   uses the active workspace folder name (`apps`, `antigravity-patcher`), with
   Windows backslash paths handled.
7. **File/folder behaviour** — real `Open File` from aux pane launches the native
   file chooser; clicking a changed file opens the file as a tab in the aux pane;
   clone currently uses a typed-path dialog/folder tree and its own editor panel.

## Implemented in this first parity batch

- Rebuilt the hub shell with a **full-width top bar**: logo menu (New
  Conversation, Search Conversations, Settings, Version, Check for Updates),
  sidebar toggle, Back/Forward, Search, update-ready pill, existing token-speed
  badge, panel toggle and compact control.
- Browser/right-panel parity (second batch): responsive 67.03% auxiliary pane
  width, centered 580 px default pane layout, home search/Open File/Browser/
  Plugins entries, no search-header above active tabs, full-bleed browser
  toolbar (back/forward/reload, site controls + URL pill, downloads, find,
  screenshot, external open), exact-size emulated viewport, and browser tab
  strip with close/new-tab in the top bar.
- Sidebar starts directly under the top bar; New Conversation has `Ctrl+N`;
  sessions use an **Idle** section, relative time labels and six-row collapse with
  **Show N More**.
- Composer: Windows `\` project-path basename fix, project/attachment icons,
  sparkle icons in the input and model chip, while retaining existing attach,
  slash/mention, model menu and send/stop behavior.
- Fixed Windows executable metadata so the app data directory stays
  `%APPDATA%\com.example\antigravity_flutter\...` instead of moving after the
  DIST-09 display-name change.

## Next parity batches (not yet complete)

- [ ] Auxiliary pane: Open File native chooser, tab strip, Preview/Raw toggle,
  file toolbar, Markdown/code/image preview, Plugins submenu list.
- [ ] Settings: Projects tab, installed-plugin sections (`apps`, `GitToken`,
  `antigravity-patcher`), Show All/Not in Project/Conversations/Give Feedback,
  Appearance seasonal touches/custom colours, Application Remote Control/WSL,
  General permission presets/voice/dictation/new-conversation default.
- [ ] Home greeting cycle, exact composer Turbo/voice controls and menu styling.
- [ ] Native custom window frame/titlebar (frameless window + drag/resize/double
  click maximize, custom min/max/close) so Windows matches the 40 px integrated
  chrome instead of stacking a native title bar.
- [ ] Sidebar project/workspace grouping, session icons, exact context menus and
  all remaining settings panes/screens measured against live app.

Note: this is a multi-pass parity effort; screenshots above are the reference
set for the next passes. Existing clone features remain in place while matching
surface-by-surface.
