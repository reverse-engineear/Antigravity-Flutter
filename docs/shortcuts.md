# Shortcuts

Keyboard shortcuts fall into two groups.

## Remappable hub actions

`lib/core/services/shortcuts.dart` lists the actions the hub dispatches itself
(`kShortcutActions`). Each has a shipped default and can be rebound in
`Settings > Shortcuts` by clicking its keycap. The table is the contract between
the dispatcher (`HubShell._shortcutBindings`) and the settings page, so a row
can never advertise a key that does nothing.

| Action | Default |
| --- | --- |
| Open Command Palette | `Ctrl+Shift+P` |
| Open File Search | `Ctrl+P` |
| New Conversation | `Ctrl+Shift+O` |
| Select Previous Conversation | `Alt+Up` |
| Select Next Conversation | `Alt+Down` |
| Open Settings | `Ctrl+,` |
| Open Keyboard Shortcuts | `Ctrl+Shift+/` |
| Cancel Generation | `Ctrl+D` |
| Toggle Sidebar | `Ctrl+B` |
| Toggle Side Panel | `Ctrl+Alt+B` |

Overrides are stored in `settings.json` as `shortcutOverrides` (action id ->
combination). An action with no entry uses its default, so a future change to a
default still reaches users who never customized it. Assigning the default
value removes the override instead of pinning it.

## Recording and conflicts

The recorder refuses a combination when:

- it does not parse (`Hyper+K`);
- it is `Esc`, which dialogs use to cancel;
- it is a printable key without `Ctrl`, `Alt` or `Cmd` (`B` alone) — this would
  intercept normal typing;
- another action already resolves to the same key combination.

Conflicts are compared by a canonical form (modifier order is irrelevant), so
`Ctrl+Alt+B` and `Alt+Ctrl+B` collide. `ShortcutMap.conflicts()` can report every
collision at once; the shipped defaults are asserted conflict-free in
`test/shortcuts_test.dart`. `AppState.setShortcut` validates again, which keeps a
bad value out of `settings.json` even if a different caller passes one.

Reset is available per action (the restart icon on a customized row), for the
whole page (`Reset all (N)`), and through the settings page's "Reset section"
action. Reset removes overrides, so the shipped defaults come back.

## Fixed shortcuts

Editor, terminal and composer keys are widget-local (`CallbackShortcuts` /
`Shortcuts` inside those panels) and are not remappable yet. The Shortcuts page
lists them under **Fixed** and says so. This is deliberate: the editor owns
`Ctrl+S`, `F12`, `F2` and friends, and a global override layer would have to
negotiate with focus per panel to avoid swallowing them.

## Limits

- One global binding layer: panel-local handlers win when they are deeper in the
  focus chain. Remapping `Ctrl+D` to a key the editor already uses means the
  editor keeps that key while focus is inside the editor.
- Bindable keys are the letters, digits, common punctuation, arrows, function
  keys and navigation keys recognized by
  `ShortcutBinding.parse`/`keyForToken`. Other media/IME keys are not bindable.
- The change applies immediately; no restart is needed.
