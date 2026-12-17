# Theming

The app ships one dark palette (the original Antigravity look) and a light
palette with the same structure. Settings > Appearance selects `system`,
`light` or `dark`, a contrast level, a font family and a base font size.

## How a palette reaches widgets

Every panel reads static getters instead of literal colors:

| Layer | Class | File |
| --- | --- | --- |
| Shell, panels, editor, terminal, browser, git, chat | `AgColors` -> `AgPalette` | `lib/core/theme.dart` |
| Hub shell, settings, home, automations, inbox | `HubColors` -> `HubPalette` | `lib/features/hub/hub_ui.dart` |
| Fenced code blocks and file previews | `SyntaxColors` -> `SyntaxPalette` | `lib/features/hub/syntax.dart` |

`AntigravityApp` resolves the effective brightness from the setting (and the
desktop when the setting is `system`), then calls `AgColors.use`,
`HubColors.use` and `SyntaxColors.use` before building `MaterialApp`. Changing
the setting rebuilds the app, so every panel picks up the new values.

The palette is process-global on purpose: this is a single-window desktop app.
That is the same assumption recorded for UX-10; a future multi-window mode has
to move the palette into an inherited scope before rendering two themes at
once.

## Tokens

Both palettes keep the same token names, so a panel is written once.

| Token | Dark | Light | Role |
| --- | --- | --- | --- |
| canvas | `#0B0C0E` | `#F6F7F9` | window background |
| surface | `#15161A` | `#FFFFFF` | cards, inputs |
| surfaceHi | `#1B1D22` | `#F1F3F6` | raised rows |
| border / borderHi | `#24262C` / `#31343C` | `#DBDFE6` / `#C3C9D4` | outlines |
| text | `#E8E9EC` | `#1B1D22` | body text |
| textDim | `#9A9FA8` | `#4E5561` | secondary text |
| textFaint | `#808690` | `#666D7A` | captions, shortcuts |
| accent | `#5B8CFF` | `#2F6BE0` | actions, focus |
| green / red / amber | `#3ECF8E` / `#F2555A` / `#E8B14C` | `#1B7F4B` / `#C62D33` / `#8A5A00` | status |

The hub palette has the same ideas under its own names (`chrome`, `card`,
`cardHi`, `menu`, `hover`, `selected`, `input`, `bubble`, `bubbleText`).

`test/theme_test.dart` computes WCAG relative luminance and asserts:

- body text >= 7:1 and dim/faint text >= 4.5:1 against canvas, surface and
  raised surfaces, in both themes and at both contrast levels;
- hub text/textBody/textDim/textFaint >= 4.5:1 against canvas, chrome, card and
  menu;
- status colors >= 4.5:1 against the background;
- `Strong` contrast moves faint to the normal dim color and dim to full text,
  and thickens `border` to `borderHi`.

`Strong` is produced by `AgPalette.contrast(strong: true)` /
`HubPalette.contrast(strong: true)`; it is applied to the active palette, so
both shipped themes are audited at once.

## Rules for new UI

1. Never write `Color(0x...)` outside `theme.dart`, `hub_ui.dart` and
   `syntax.dart`. `grep -rn "Color(0x" lib` is the audit: it must only list
   those three files plus generated code.
2. Use the semantic token, not the nearest-looking value. Backgrounds are
   `canvas`/`surface`, outlines are `border`/`borderHi`, text is
   `text`/`textDim`/`textFaint`, status is `green`/`red`/`amber`.
3. Translucent tints (banner backgrounds, watermark marks) are built from a
   token, e.g. `HubColors.amber.withValues(alpha: 0.12)`, never a fixed dark
   hex that assumes a black canvas.
4. Syntax colors come from `SyntaxColors`; the dark set is VS Code Dark+, the
   light set is Light+ with the same token roles.
5. A widget test that mounts a panel in isolation gets the dark palette (the
   shipped look). A test that needs light calls `AgColors.use(...)` and resets
   it in `tearDown`, as `test/theme_test.dart` does.

## Font and scale

`uiFont` is a family name or `System` (the bundled default, Liberation Sans).
`uiFontSize` is clamped to 11-20 and applied as a `MediaQuery` text scale of
`size / 13`; 13 px is 1.0x. Scaled text can overflow fixed-height chrome rows at
the largest sizes; the setting is capped at 20 px for that reason.

## Audit result

Before UX-05, 173 literal colors lived in panels (157 outside `hub_ui.dart`),
most of them near-duplicates of palette values. They are now mapped to tokens; the remaining colors are the
three palette source files. The mapping intentionally normalizes a few
one-off grays (for example `#2E2E33` and `#303034` both became `borderHi`), so
the dark theme can differ by a few RGB steps from the pre-audit screenshots.
Dark `textFaint` was also raised from `#666B74` to `#808690` (hub:
`#717177` -> `#8C8C95`) to reach the 4.5:1 floor.

## Known limitations

- The desktop's high-contrast mode is not detected automatically; the user
  chooses `Strong`.
- The palette is per process, not per window (see above).
- Third-party fonts are not bundled; selecting a family that is not installed
  falls back through the system list.
- `docs/screenshot.png` still shows the dark theme.
