/// User-remappable keyboard shortcuts.
///
/// The hub dispatches its global keys through [kShortcutActions]; each action
/// has a shipped default and an optional override stored in
/// `AppSettings.shortcutOverrides`. This file is the single source of truth for
/// parsing, validation and conflict detection, so the settings UI and the
/// runtime dispatcher cannot disagree about what a binding means.
///
/// Scope: only the shortcuts listed here are remappable. Editor, terminal and
/// composer keys are widget-local (`CallbackShortcuts`/`Shortcuts` inside those
/// panels) and stay fixed; the Shortcuts page labels the rest of the table
/// "Fixed".
library;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// A parsed key combination: one logical key plus its modifiers.
class ShortcutBinding {
  final LogicalKeyboardKey key;
  final bool control;
  final bool shift;
  final bool alt;
  final bool meta;

  const ShortcutBinding(
    this.key, {
    this.control = false,
    this.shift = false,
    this.alt = false,
    this.meta = false,
  });

  /// Canonical, human-readable form used in settings JSON, for example
  /// `Ctrl+Shift+P`. Parsing this back yields the same binding.
  String get label {
    final parts = <String>[];
    if (control) parts.add('Ctrl');
    if (alt) parts.add('Alt');
    if (shift) parts.add('Shift');
    if (meta) parts.add('Meta');
    parts.add(keyLabelOf(key));
    return parts.join('+');
  }

  /// Order-independent identity used to compare two bindings.
  String get canonical =>
      '${control ? 1 : 0}${alt ? 1 : 0}'
      '${shift ? 1 : 0}${meta ? 1 : 0}:${key.keyId}';

  SingleActivator get activator => SingleActivator(
    key,
    control: control,
    shift: shift,
    alt: alt,
    meta: meta,
  );

  bool get hasModifier => control || alt || meta;

  /// Parse `Ctrl+Shift+P` style text. Return null for anything unrecognized so
  /// callers can surface an error instead of silently binding nothing.
  static ShortcutBinding? parse(String text) {
    final tokens = text
        .split('+')
        .map((token) => token.trim())
        .where((token) => token.isNotEmpty)
        .toList();
    if (tokens.isEmpty) return null;

    var control = false;
    var shift = false;
    var alt = false;
    var meta = false;
    for (final token in tokens.take(tokens.length - 1)) {
      switch (token.toLowerCase()) {
        case 'ctrl':
        case 'control':
          control = true;
        case 'shift':
          shift = true;
        case 'alt':
        case 'option':
          alt = true;
        case 'meta':
        case 'cmd':
        case 'command':
        case 'win':
          meta = true;
        default:
          return null;
      }
    }

    final key = keyForToken(tokens.last);
    if (key == null) return null;
    return ShortcutBinding(
      key,
      control: control,
      shift: shift,
      alt: alt,
      meta: meta,
    );
  }

  /// A modifier held on its own is not a shortcut; the recorder ignores it
  /// instead of binding "Ctrl".
  static bool isModifier(LogicalKeyboardKey key) =>
      key == LogicalKeyboardKey.control ||
      key == LogicalKeyboardKey.controlLeft ||
      key == LogicalKeyboardKey.controlRight ||
      key == LogicalKeyboardKey.shift ||
      key == LogicalKeyboardKey.shiftLeft ||
      key == LogicalKeyboardKey.shiftRight ||
      key == LogicalKeyboardKey.alt ||
      key == LogicalKeyboardKey.altLeft ||
      key == LogicalKeyboardKey.altRight ||
      key == LogicalKeyboardKey.meta ||
      key == LogicalKeyboardKey.metaLeft ||
      key == LogicalKeyboardKey.metaRight;

  /// A bare printable key would swallow typing in every text field, so it must
  /// carry Ctrl, Alt or Cmd. Function keys and arrows are allowed bare.
  static bool needsModifier(LogicalKeyboardKey key) {
    final label = key.keyLabel;
    if (label.length == 1) {
      final code = label.codeUnitAt(0);
      return code >= 0x20 && code < 0x7f;
    }
    return key == LogicalKeyboardKey.space ||
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.tab ||
        key == LogicalKeyboardKey.backspace ||
        key == LogicalKeyboardKey.delete;
  }

  @override
  bool operator ==(Object other) =>
      other is ShortcutBinding && other.canonical == canonical;

  @override
  int get hashCode => canonical.hashCode;
}

const Map<String, LogicalKeyboardKey> _letters = {
  'a': LogicalKeyboardKey.keyA,
  'b': LogicalKeyboardKey.keyB,
  'c': LogicalKeyboardKey.keyC,
  'd': LogicalKeyboardKey.keyD,
  'e': LogicalKeyboardKey.keyE,
  'f': LogicalKeyboardKey.keyF,
  'g': LogicalKeyboardKey.keyG,
  'h': LogicalKeyboardKey.keyH,
  'i': LogicalKeyboardKey.keyI,
  'j': LogicalKeyboardKey.keyJ,
  'k': LogicalKeyboardKey.keyK,
  'l': LogicalKeyboardKey.keyL,
  'm': LogicalKeyboardKey.keyM,
  'n': LogicalKeyboardKey.keyN,
  'o': LogicalKeyboardKey.keyO,
  'p': LogicalKeyboardKey.keyP,
  'q': LogicalKeyboardKey.keyQ,
  'r': LogicalKeyboardKey.keyR,
  's': LogicalKeyboardKey.keyS,
  't': LogicalKeyboardKey.keyT,
  'u': LogicalKeyboardKey.keyU,
  'v': LogicalKeyboardKey.keyV,
  'w': LogicalKeyboardKey.keyW,
  'x': LogicalKeyboardKey.keyX,
  'y': LogicalKeyboardKey.keyY,
  'z': LogicalKeyboardKey.keyZ,
};

const Map<String, LogicalKeyboardKey> _digits = {
  '0': LogicalKeyboardKey.digit0,
  '1': LogicalKeyboardKey.digit1,
  '2': LogicalKeyboardKey.digit2,
  '3': LogicalKeyboardKey.digit3,
  '4': LogicalKeyboardKey.digit4,
  '5': LogicalKeyboardKey.digit5,
  '6': LogicalKeyboardKey.digit6,
  '7': LogicalKeyboardKey.digit7,
  '8': LogicalKeyboardKey.digit8,
  '9': LogicalKeyboardKey.digit9,
};

const Map<String, LogicalKeyboardKey> _named = {
  ',': LogicalKeyboardKey.comma,
  '.': LogicalKeyboardKey.period,
  '/': LogicalKeyboardKey.slash,
  ';': LogicalKeyboardKey.semicolon,
  '`': LogicalKeyboardKey.backquote,
  '[': LogicalKeyboardKey.bracketLeft,
  ']': LogicalKeyboardKey.bracketRight,
  '-': LogicalKeyboardKey.minus,
  '=': LogicalKeyboardKey.equal,
  r'\': LogicalKeyboardKey.backslash,
  "'": LogicalKeyboardKey.quote,
  'space': LogicalKeyboardKey.space,
  'tab': LogicalKeyboardKey.tab,
  'enter': LogicalKeyboardKey.enter,
  'return': LogicalKeyboardKey.enter,
  'escape': LogicalKeyboardKey.escape,
  'esc': LogicalKeyboardKey.escape,
  'backspace': LogicalKeyboardKey.backspace,
  'delete': LogicalKeyboardKey.delete,
  'insert': LogicalKeyboardKey.insert,
  'home': LogicalKeyboardKey.home,
  'end': LogicalKeyboardKey.end,
  'pageup': LogicalKeyboardKey.pageUp,
  'pagedown': LogicalKeyboardKey.pageDown,
  'arrowup': LogicalKeyboardKey.arrowUp,
  'arrowdown': LogicalKeyboardKey.arrowDown,
  'arrowleft': LogicalKeyboardKey.arrowLeft,
  'arrowright': LogicalKeyboardKey.arrowRight,
  'up': LogicalKeyboardKey.arrowUp,
  'down': LogicalKeyboardKey.arrowDown,
  'left': LogicalKeyboardKey.arrowLeft,
  'right': LogicalKeyboardKey.arrowRight,
  'f1': LogicalKeyboardKey.f1,
  'f2': LogicalKeyboardKey.f2,
  'f3': LogicalKeyboardKey.f3,
  'f4': LogicalKeyboardKey.f4,
  'f5': LogicalKeyboardKey.f5,
  'f6': LogicalKeyboardKey.f6,
  'f7': LogicalKeyboardKey.f7,
  'f8': LogicalKeyboardKey.f8,
  'f9': LogicalKeyboardKey.f9,
  'f10': LogicalKeyboardKey.f10,
  'f11': LogicalKeyboardKey.f11,
  'f12': LogicalKeyboardKey.f12,
};

/// Look up a key by its short token (`p`, `,`, `f5`, `arrowup`).
LogicalKeyboardKey? keyForToken(String token) {
  final lower = token.toLowerCase();
  final letter = _letters[lower];
  if (letter != null) return letter;
  final named = _named[lower];
  if (named != null) return named;
  return _digits[lower];
}

/// Display label for a keycap (`Arrow Up`, `,`, `P`).
String keyLabelOf(LogicalKeyboardKey key) {
  switch (key) {
    case LogicalKeyboardKey.arrowUp:
      return 'Up';
    case LogicalKeyboardKey.arrowDown:
      return 'Down';
    case LogicalKeyboardKey.arrowLeft:
      return 'Left';
    case LogicalKeyboardKey.arrowRight:
      return 'Right';
    case LogicalKeyboardKey.space:
      return 'Space';
    case LogicalKeyboardKey.escape:
      return 'Esc';
    case LogicalKeyboardKey.backquote:
      return '`';
    case LogicalKeyboardKey.backslash:
      return r'\';
  }
  final label = key.keyLabel;
  return label.isEmpty ? '?' : label;
}

/// One command the hub can run from the keyboard.
class ShortcutAction {
  final String id;
  final String label;
  final String section;
  final String defaultBinding;

  const ShortcutAction({
    required this.id,
    required this.label,
    required this.section,
    required this.defaultBinding,
  });
}

/// The remappable set. Every entry is dispatched by `HubShell`, so the table
/// never advertises a key that does nothing.
const List<ShortcutAction> kShortcutActions = [
  ShortcutAction(
    id: 'command_palette',
    label: 'Open Command Palette',
    section: 'Navigation',
    defaultBinding: 'Ctrl+Shift+P',
  ),
  ShortcutAction(
    id: 'file_search',
    label: 'Open File Search',
    section: 'Navigation',
    defaultBinding: 'Ctrl+P',
  ),
  ShortcutAction(
    id: 'new_conversation',
    label: 'New Conversation',
    section: 'Navigation',
    defaultBinding: 'Ctrl+Shift+O',
  ),
  ShortcutAction(
    id: 'prev_conversation',
    label: 'Select Previous Conversation',
    section: 'Navigation',
    defaultBinding: 'Alt+Up',
  ),
  ShortcutAction(
    id: 'next_conversation',
    label: 'Select Next Conversation',
    section: 'Navigation',
    defaultBinding: 'Alt+Down',
  ),
  ShortcutAction(
    id: 'settings',
    label: 'Open Settings',
    section: 'Navigation',
    defaultBinding: 'Ctrl+,',
  ),
  ShortcutAction(
    id: 'shortcuts',
    label: 'Open Keyboard Shortcuts',
    section: 'Navigation',
    defaultBinding: 'Ctrl+Shift+/',
  ),
  ShortcutAction(
    id: 'stop_generation',
    label: 'Cancel Generation',
    section: 'Conversation',
    defaultBinding: 'Ctrl+D',
  ),
  ShortcutAction(
    id: 'toggle_sidebar',
    label: 'Toggle Sidebar',
    section: 'Layout',
    defaultBinding: 'Ctrl+B',
  ),
  ShortcutAction(
    id: 'toggle_panel',
    label: 'Toggle Side Panel',
    section: 'Layout',
    defaultBinding: 'Ctrl+Alt+B',
  ),
];

ShortcutAction? shortcutAction(String id) {
  for (final action in kShortcutActions) {
    if (action.id == id) return action;
  }
  return null;
}

/// Two actions resolving to the same key combination.
class ShortcutConflict {
  final String canonical;
  final List<ShortcutAction> actions;

  const ShortcutConflict(this.canonical, this.actions);

  /// Human label for the combination, taken from the first action's binding.
  String get label => actions.first.label;
}

/// Effective bindings: shipped defaults plus the user's overrides.
class ShortcutMap {
  /// Action id -> binding text. Only overrides are stored.
  final Map<String, String> overrides;

  const ShortcutMap([this.overrides = const {}]);

  factory ShortcutMap.fromJson(Map<String, dynamic> json) => ShortcutMap({
    for (final entry in json.entries)
      if (shortcutAction(entry.key) != null && entry.value is String)
        entry.key: entry.value as String,
  });

  Map<String, String> toJson() => Map<String, String>.of(overrides);

  String? overrideFor(String actionId) => overrides[actionId];

  String bindingFor(ShortcutAction action) =>
      overrides[action.id] ?? action.defaultBinding;

  ShortcutBinding? parsedFor(ShortcutAction action) =>
      ShortcutBinding.parse(bindingFor(action));

  bool isCustomized(String actionId) => overrides.containsKey(actionId);

  /// Number of actions the user has changed; the Shortcuts page uses it for
  /// the "Reset all" affordance.
  int get customizedCount => overrides.length;

  /// Set (or reset with a null/blank value) one action. Assigning the shipped
  /// default removes the override instead of pinning it, so a later change to
  /// the default still reaches the user.
  ShortcutMap assign(String actionId, String? binding) {
    final action = shortcutAction(actionId);
    if (action == null) return this;
    final next = Map<String, String>.of(overrides);
    final trimmed = binding?.trim() ?? '';
    if (trimmed.isEmpty || trimmed == action.defaultBinding) {
      next.remove(actionId);
    } else {
      next[actionId] = trimmed;
    }
    return ShortcutMap(next);
  }

  ShortcutMap reset(String actionId) {
    final next = Map<String, String>.of(overrides)..remove(actionId);
    return ShortcutMap(next);
  }

  ShortcutMap resetAll() => const ShortcutMap();

  /// Conflicts across all actions. The settings UI surfaces these and the test
  /// suite asserts the shipped defaults are conflict-free.
  List<ShortcutConflict> conflicts() {
    final byCanonical = <String, List<ShortcutAction>>{};
    for (final action in kShortcutActions) {
      final binding = parsedFor(action);
      if (binding == null) continue;
      byCanonical.putIfAbsent(binding.canonical, () => []).add(action);
    }
    return [
      for (final entry in byCanonical.entries)
        if (entry.value.length > 1) ShortcutConflict(entry.key, entry.value),
    ];
  }

  /// The action already using [binding], ignoring [actionId]. Used by the
  /// recorder to refuse a duplicate instead of silently shadowing a command.
  ShortcutAction? holderOf(String actionId, ShortcutBinding binding) {
    for (final action in kShortcutActions) {
      if (action.id == actionId) continue;
      if (parsedFor(action)?.canonical == binding.canonical) return action;
    }
    return null;
  }
}

/// Validate a proposed binding for [actionId] against [map].
///
/// Returns a user-facing problem, or null when the binding can be saved.
String? validateShortcut(String actionId, String text, ShortcutMap map) {
  final binding = ShortcutBinding.parse(text);
  if (binding == null) {
    return '"$text" is not a key combination. Use names like Ctrl+Shift+P.';
  }
  if (binding.key == LogicalKeyboardKey.escape) {
    return 'Esc cancels dialogs; pick another key.';
  }
  if (ShortcutBinding.needsModifier(binding.key) && !binding.hasModifier) {
    return '${keyLabelOf(binding.key)} needs Ctrl, Alt or Cmd '
        'so it does not eat normal typing.';
  }
  final holder = map.holderOf(actionId, binding);
  if (holder != null) {
    return '${binding.label} is already used by ${holder.label}.';
  }
  return null;
}
