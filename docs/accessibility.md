# Accessibility statement

This is a **self-assessment** (VPAT-style summary) for the desktop Flutter
build. It has not been audited by an independent third party and no formal
conformance level is claimed. Gaps listed below are tracked in `task.md`
(UX-04) and will change as the work lands.

## What is in place

- **Keyboard shortcuts** for the ten hub actions, remappable in Settings;
  Enter sends, Shift+Enter inserts a newline, Esc closes dialogs/palettes.
- **Focus traversal** follows Material's default reading order in dialogs,
  settings and the composer; text fields expose labels/hints.
- **Text scaling**: Settings → Appearance has a UI font-size setting that scales
  the whole app with `TextScaler.linear`.
- **Reduced motion**: Settings → Appearance → Reduce motion sets
  `MediaQueryData.disableAnimations` (also honours the OS reduced-motion flag).
- **Visible focus**: custom model/project chips are keyboard-focusable with an
  accent focus border and Enter/Space activation; Material controls keep the
  default focus highlight.
- **Contrast presets**: Settings → Appearance offers dimmed and high-contrast
  palettes in dark and light themes.
- **Status without colour alone**: permission, recovery, crash and budget
  states pair colour with text and an icon; tooltips label icon-only buttons.
- **Screen-reader smoke**: most Material controls (buttons, switches, menus,
  lists) get semantics from their labels and tooltips; the semantic tree is
  exposed to the platform accessibility bridge.

## VPAT-style summary (WCAG 2.1 A/AA, desktop)

| Area | Status | Notes |
| --- | --- | --- |
| 1.1 Text alternatives | Partially supported | Icon buttons have tooltips; the canvas browser preview and live terminal grid are not described for screen readers. |
| 1.2 Time-based media | Not applicable | No video/audio content produced by the app itself. |
| 1.3 Adaptable | Partially supported | Standard Flutter widget semantics; custom-painted timeline/browser frame lack structural roles. |
| 1.4 Distinguishable | Partially supported | Theme contrast and text scaling settings exist; not verified against every colour pair. |
| 2.1 Keyboard accessible | Partially supported | Shortcuts and form focus work; full keyboard traversal of the browser preview and terminal is limited (terminal relies on its own key handling). |
| 2.2 Enough time | Supported | Reads/approvals wait for the user; recovery and updates are user-controlled; no auto-dismissing critical dialogs. |
| 2.3 Seizures | Supported | No flashing content. |
| 2.4 Navigable | Partially supported | Focus order follows widget order; no skip links; visible focus ring is Material's default. |
| 3.1 Readable | Partially supported | English only; no i18n yet (UX-03). |
| 3.2 Predictable | Supported | Approval and destructive-action expectations are stable; mode chips show the active mode. |
| 3.3 Input assistance | Partially supported | Actionable error cards explain cause/next step; form validation is basic. |
| 4.1 Compatible | Partially supported | Material semantics used; no formal assistive-technology test pass yet. |

## Verification in this tree

- `test/accessibility_test.dart`: HubShell exposes semantics labels for the
  composer (`Message to agent`), model chip (`Model: …`), context button
  (`Add context`, button role); `HubIconButton`/`IconSquareButton` carry a
  `Semantics(button: true, label: tooltip)` wrapper. The test also drives Tab
  and Shift+Tab through the settings dialog and asserts focus moves
  (not trapped).
- `test/shortcuts_test.dart`: remappable keyboard shortcuts cover the ten hub
  actions, including sidebar toggling and command palette.

- `test/accessibility_test.dart` additionally checks the model chip activates
  with Enter, reduce-motion maps to `disableAnimations`, and the storage
  round-trip of `reduceMotion`.

## Known limitations

- No screen-reader testing with Orca, NVDA or VoiceOver has been done on this
  tree; the browser preview canvas and terminal grid are the main blind spots.
- No WCAG contrast measurement tool is run in CI.
- Interface strings are not localised; a few labels come from the model output
  or provider names.
- Voice/completion features may not announce state changes.

## Feedback

Report accessibility barriers with the form in Settings → Feedback or as a
GitHub issue using the accessibility label; include the platform, input method
(keyboard/screen reader) and the screen involved.
