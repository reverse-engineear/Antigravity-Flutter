/// A composer slash command. Kept separate from the widget layer so the parsing
/// rules are testable without Flutter.
class SlashCommandSpec {
  final String name;
  final String hint;

  const SlashCommandSpec(this.name, this.hint);
}

const List<SlashCommandSpec> kSlashCommands = [
  SlashCommandSpec('new', 'Start a new conversation'),
  SlashCommandSpec(
      'clear', 'Clear this conversation, keeping it in the sidebar'),
  SlashCommandSpec('model', 'Open the model picker'),
  SlashCommandSpec('settings', 'Open settings'),
  SlashCommandSpec('editor', 'Toggle the editor pane'),
  SlashCommandSpec('terminal', 'Toggle the terminal'),
  SlashCommandSpec('panel', 'Toggle the agent panel'),
  SlashCommandSpec('rules', 'Reload workspace rules'),
  SlashCommandSpec('mcp', 'Reconnect MCP servers'),
  SlashCommandSpec('help', 'Commands, tools and permissions'),
];

class SlashCommandMatch {
  final String name;
  final String args;
  final bool known;

  const SlashCommandMatch({
    required this.name,
    required this.args,
    required this.known,
  });
}

/// Matches a leading `/command` (with optional arguments). Plain text and
/// command names containing no known entry still return a match with
/// `known: false` so the UI can explain the unknown command; text without a
/// leading slash returns null.
SlashCommandMatch? parseSlashCommand(String text) {
  final trimmed = text.trimLeft();
  if (!trimmed.startsWith('/')) return null;
  final body = trimmed.substring(1);
  if (body.isEmpty) return null;
  final space = body.indexOf(RegExp(r'\s'));
  final name = (space < 0 ? body : body.substring(0, space)).toLowerCase();
  final args = space < 0 ? '' : body.substring(space).trim();
  return SlashCommandMatch(
    name: name,
    args: args,
    known: kSlashCommands.any((spec) => spec.name == name),
  );
}
