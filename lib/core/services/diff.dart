/// Line-based unified diff used by tool results and the editor's change view.
///
/// The algorithm keeps the common prefix and suffix, then emits one hunk with
/// [context] lines around the changed region. That is enough for the "what did
/// the agent change" view and for tool cards; it is not a patch tool.
String unifiedDiff(
  String before,
  String after, {
  String label = '',
  int context = 3,
}) {
  if (before == after) return '';
  final oldLines = before.split('\n');
  final newLines = after.split('\n');
  var prefix = 0;
  while (prefix < oldLines.length &&
      prefix < newLines.length &&
      oldLines[prefix] == newLines[prefix]) {
    prefix++;
  }
  var suffix = 0;
  while (suffix < oldLines.length - prefix &&
      suffix < newLines.length - prefix &&
      oldLines[oldLines.length - 1 - suffix] ==
          newLines[newLines.length - 1 - suffix]) {
    suffix++;
  }
  final oldChanged = oldLines.length - prefix - suffix;
  final newChanged = newLines.length - prefix - suffix;
  final lead = prefix > context ? context : prefix;
  final trail = suffix > context ? context : suffix;
  final oldStart = prefix - lead;
  final newStart = prefix - lead;
  final oldCount = lead + oldChanged + trail;
  final newCount = lead + newChanged + trail;
  final buffer = StringBuffer()
    ..writeln('--- a/$label')
    ..writeln('+++ b/$label')
    ..writeln('@@ -${oldStart + 1},$oldCount +${newStart + 1},$newCount @@');
  for (var i = 0; i < lead; i++) {
    buffer.writeln('  ${oldLines[prefix - lead + i]}');
  }
  for (var i = 0; i < oldChanged; i++) {
    buffer.writeln('- ${oldLines[prefix + i]}');
  }
  for (var i = 0; i < newChanged; i++) {
    buffer.writeln('+ ${newLines[prefix + i]}');
  }
  for (var i = 0; i < trail; i++) {
    buffer.writeln('  ${oldLines[oldLines.length - suffix + i]}');
  }
  return buffer.toString();
}

/// Added/removed line counts, for the editor's change label.
({int added, int removed}) diffStat(String before, String after) {
  final oldLines = before.split('\n');
  final newLines = after.split('\n');
  var prefix = 0;
  while (prefix < oldLines.length &&
      prefix < newLines.length &&
      oldLines[prefix] == newLines[prefix]) {
    prefix++;
  }
  var suffix = 0;
  while (suffix < oldLines.length - prefix &&
      suffix < newLines.length - prefix &&
      oldLines[oldLines.length - 1 - suffix] ==
          newLines[newLines.length - 1 - suffix]) {
    suffix++;
  }
  return (
    added: newLines.length - prefix - suffix,
    removed: oldLines.length - prefix - suffix,
  );
}
