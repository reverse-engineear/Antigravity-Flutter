import 'package:flutter/material.dart';

/// Token colours for code shown in the hub: the familiar VS Code Dark+ set, so
/// a tool card reads like the editor the agent is working in.
abstract final class SyntaxColors {
  /// Default code colour; operators, punctuation and identifiers.
  static const text = Color(0xFFD4D4D4);

  /// Control flow: if, for, return, and the like.
  static const keyword = Color(0xFFC586C0);

  /// Declarations: class, void, var, def, import.
  static const declaration = Color(0xFF569CD6);

  /// String literals, including quoted shell arguments.
  static const string = Color(0xFFCE9178);

  /// Comments, which should recede.
  static const comment = Color(0xFF6A9955);

  /// Numeric literals.
  static const number = Color(0xFFB5CEA8);

  /// Types and capitalised class-like names.
  static const type = Color(0xFF4EC9B0);

  /// Anything that is being called.
  static const call = Color(0xFFDCDCAA);

  /// Shell variables and interpolation.
  static const variable = Color(0xFF9CDCFE);
}

/// The languages the tokenizer knows. Anything else renders as plain code so
/// the text is still monospaced and selectable.
enum SyntaxLanguage {
  dart,
  python,
  javascript,
  typescript,
  json,
  yaml,
  shell,
  plain;

  /// A short label for the language chip on a code block.
  String get label => switch (this) {
        SyntaxLanguage.dart => 'dart',
        SyntaxLanguage.python => 'python',
        SyntaxLanguage.javascript => 'javascript',
        SyntaxLanguage.typescript => 'typescript',
        SyntaxLanguage.json => 'json',
        SyntaxLanguage.yaml => 'yaml',
        SyntaxLanguage.shell => 'shell',
        SyntaxLanguage.plain => 'text',
      };
}

/// Detection from a file path, so a written file previews in its own language.
SyntaxLanguage syntaxLanguageForPath(String path) {
  final name = path.trim().toLowerCase().split('/').last;
  return switch (name) {
    'dockerfile' => SyntaxLanguage.shell,
    'makefile' || 'gemfile' || 'rakefile' => SyntaxLanguage.shell,
    '.bashrc' || '.zshrc' || '.profile' || '.env' => SyntaxLanguage.shell,
    _ => _fromToken(name.contains('.') ? name.split('.').last : ''),
  };
}

/// Detection from a markdown fence info string (`language-python`, `python`).
SyntaxLanguage syntaxLanguageForName(String name) {
  final token = name.toLowerCase().replaceFirst('language-', '').trim();
  return switch (token) {
    'console' || 'shell' || 'sh' || 'bash' || 'zsh' || 'terminal' =>
      SyntaxLanguage.shell,
    _ => _fromToken(token),
  };
}

SyntaxLanguage _fromToken(String token) => switch (token) {
      'dart' => SyntaxLanguage.dart,
      'py' || 'pyi' || 'python' => SyntaxLanguage.python,
      'js' || 'jsx' || 'mjs' || 'cjs' || 'javascript' =>
        SyntaxLanguage.javascript,
      'ts' || 'tsx' || 'typescript' => SyntaxLanguage.typescript,
      'json' || 'jsonc' => SyntaxLanguage.json,
      'yaml' || 'yml' => SyntaxLanguage.yaml,
      'sh' || 'bash' || 'zsh' || 'fish' || 'shell' => SyntaxLanguage.shell,
      _ => SyntaxLanguage.plain,
    };

/// Splits [source] into coloured spans. The scan is a single alternation so
/// comments and strings cannot be re-tokenised by what they contain.
TextSpan highlightCode(
  String source,
  SyntaxLanguage language, {
  required TextStyle base,
}) {
  final pattern = _patterns[language];
  if (pattern == null) return TextSpan(text: source, style: base);
  final children = <TextSpan>[];
  var index = 0;
  for (final match in pattern.allMatches(source)) {
    if (match.start > index) {
      children.add(TextSpan(
        text: source.substring(index, match.start),
        style: base,
      ));
    }
    children.add(TextSpan(
      text: match.group(0),
      style: base.copyWith(color: _colorOf(match) ?? base.color),
    ));
    index = match.end;
  }
  if (index < source.length) {
    children.add(TextSpan(text: source.substring(index), style: base));
  }
  return TextSpan(children: children, style: base);
}

Color? _colorOf(RegExpMatch match) {
  for (var group = 1; group <= 11; group++) {
    if (match.group(group) == null) continue;
    return switch (group) {
      1 || 2 => SyntaxColors.comment,
      3 || 4 || 5 || 6 => SyntaxColors.string,
      7 => SyntaxColors.number,
      8 => SyntaxColors.keyword,
      9 => SyntaxColors.declaration,
      10 => SyntaxColors.type,
      11 => SyntaxColors.call,
      _ => SyntaxColors.text,
    };
  }
  return null;
}

// Group order is shared by every language so [_colorOf] can colour by index:
// 1 block comment, 2 line comment, 3-6 strings, 7 number, 8 control keyword,
// 9 declaration keyword, 10 type, 11 call.
const _never = r'(?!x)x';
const _number = r'\b\d+(?:\.\d+)?\b';
const _type = r'\b[A-Z][A-Za-z0-9_]*\b';
const _call = r'\b[a-zA-Z_][A-Za-z0-9_]*(?=\s*\()';
const _sqlDouble = r'"(?:\\.|[^"\\\n])*"';
const _sqlSingle = r"'(?:\\.|[^'\\\n])*'";
const _triple = r'"""[\s\S]*?"""' '|' r"'''[\s\S]*?'''";

String _words(Iterable<String> words) {
  final kept = words.where((word) => word.trim().isNotEmpty).toList();
  return kept.isEmpty ? _never : '\\b(?:${kept.join('|')})\\b';
}

String _pattern({
  String block = _never,
  String line = _never,
  String extraString = _never,
  required List<String> control,
  required List<String> declaration,
}) =>
    '($block)|($line)|($_triple)|($_sqlDouble)|($_sqlSingle)|($extraString)'
    '|($_number)|(${_words(control)})|(${_words(declaration)})|($_type)|($_call)';

const _dartControl = [
  'if', 'else', 'for', 'while', 'do', 'switch', 'case', 'default', 'try',
  'catch', 'finally', 'throw', 'rethrow', 'return', 'break', 'continue',
  'yield', 'await', 'async', 'is', 'as', 'in', 'assert', 'new',
  'true', 'false', 'null', 'this', 'super',
];

const _dartDeclaration = [
  'abstract', 'base', 'class', 'const', 'covariant', 'deferred', 'dynamic',
  'enum', 'export', 'extends', 'extension', 'external', 'factory', 'final',
  'Function', 'get', 'hide', 'implements', 'import', 'interface', 'late',
  'library', 'mixin', 'on', 'operator', 'part', 'required', 'sealed', 'set',
  'show', 'static', 'typedef', 'var', 'void', 'when', 'with',
];

const _pythonControl = [
  'if', 'elif', 'else', 'for', 'while', 'break', 'continue', 'return',
  'yield', 'try', 'except', 'finally', 'raise', 'assert', 'with', 'as',
  'await', 'async', 'in', 'is', 'not', 'and', 'or', 'lambda', 'pass',
  'del', 'global', 'True', 'False', 'None', 'self',
];

const _pythonDeclaration = ['def', 'class', 'from', 'import', 'nonlocal'];

const _jsControl = [
  'if', 'else', 'for', 'while', 'do', 'switch', 'case', 'default', 'break',
  'continue', 'return', 'try', 'catch', 'finally', 'throw', 'new', 'typeof',
  'instanceof', 'in', 'of', 'yield', 'await', 'async', 'this', 'super',
  'true', 'false', 'null', 'undefined',
];

const _jsDeclaration = [
  'var', 'let', 'const', 'function', 'class', 'extends', 'implements',
  'interface', 'type', 'enum', 'export', 'import', 'from', 'static',
  'public', 'private', 'protected', 'readonly', 'abstract', 'declare',
  'namespace', 'get', 'set',
];

const _shellControl = [
  'if', 'then', 'else', 'elif', 'fi', 'for', 'in', 'do', 'done', 'case',
  'esac', 'while', 'until', 'return', 'exit', 'function',
];

const _shellDeclaration = ['export', 'local', 'readonly', 'declare', 'source'];

final _patterns = <SyntaxLanguage, RegExp>{
  SyntaxLanguage.dart: RegExp(_pattern(
    block: r'/\*[\s\S]*?\*/',
    line: r'//[^\n]*',
    control: _dartControl,
    declaration: _dartDeclaration,
  )),
  SyntaxLanguage.python: RegExp(_pattern(
    line: r'#[^\n]*',
    control: _pythonControl,
    declaration: _pythonDeclaration,
  )),
  SyntaxLanguage.javascript: RegExp(_pattern(
    block: r'/\*[\s\S]*?\*/',
    line: r'//[^\n]*',
    extraString: r'`(?:\\.|[^`\\])*`',
    control: _jsControl,
    declaration: _jsDeclaration,
  )),
  SyntaxLanguage.typescript: RegExp(_pattern(
    block: r'/\*[\s\S]*?\*/',
    line: r'//[^\n]*',
    extraString: r'`(?:\\.|[^`\\])*`',
    control: _jsControl,
    declaration: _jsDeclaration,
  )),
  SyntaxLanguage.json: RegExp(_pattern(
    control: const ['true', 'false', 'null'],
    declaration: const [],
  )),
  SyntaxLanguage.yaml: RegExp(_pattern(
    line: r'#[^\n]*',
    control: const ['true', 'false', 'null', 'yes', 'no'],
    declaration: const [],
  )),
  SyntaxLanguage.shell: RegExp(_pattern(
    line: r'#[^\n]*',
    control: _shellControl,
    declaration: _shellDeclaration,
  )),
};
