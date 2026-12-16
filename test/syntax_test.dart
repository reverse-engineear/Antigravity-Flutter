import 'package:antigravity_flutter/features/hub/syntax.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// The tokenizer feeds the tool cards and markdown fences, so its group →
/// colour mapping is what the user actually sees; assert on the colours
/// rather than on the spans' string form.
void main() {
  const base = TextStyle(color: SyntaxColors.text);

  List<(String, Color?)> pieces(String source, SyntaxLanguage language) {
    final span = highlightCode(source, language, base: base);
    return [
      for (final child in (span.children ?? const <InlineSpan>[]))
        if (child is TextSpan) (child.text ?? '', child.style?.color),
    ];
  }

  Color? colorOf(String source, SyntaxLanguage language, String text) =>
      pieces(source, language)
          .firstWhere((piece) => piece.$1.contains(text),
              orElse: () => ('', null))
          .$2;

  test('shell commands colour quoted arguments', () {
    const source = r'echo "EXIT_CODE=$?"';
    expect(colorOf(source, SyntaxLanguage.shell, 'EXIT_CODE'), SyntaxColors.string);
  });

  test('python docstrings, keywords and numbers', () {
    const source = '"""Print."""\nif x == 4:\n    pass\n';
    expect(colorOf(source, SyntaxLanguage.python, 'Print'), SyntaxColors.string);
    expect(colorOf(source, SyntaxLanguage.python, 'if'), SyntaxColors.keyword);
    expect(colorOf(source, SyntaxLanguage.python, '4'), SyntaxColors.number);
  });

  test('dart comments, declarations and calls', () {
    const source = '// note\nfinal void run() {}\n';
    expect(colorOf(source, SyntaxLanguage.dart, '// note'), SyntaxColors.comment);
    expect(colorOf(source, SyntaxLanguage.dart, 'final'), SyntaxColors.declaration);
    expect(colorOf(source, SyntaxLanguage.dart, 'run'), SyntaxColors.call);
  });

  test('paths and fence names resolve to a language', () {
    expect(syntaxLanguageForPath('/w/greet.py'), SyntaxLanguage.python);
    expect(syntaxLanguageForPath('lib/a.dart'), SyntaxLanguage.dart);
    expect(syntaxLanguageForPath('Makefile'), SyntaxLanguage.shell);
    expect(syntaxLanguageForName('language-python'), SyntaxLanguage.python);
    expect(syntaxLanguageForName('console'), SyntaxLanguage.shell);
    expect(syntaxLanguageForName(''), SyntaxLanguage.plain);
  });

  test('plain text is left as a single span', () {
    final span = highlightCode('hello world', SyntaxLanguage.plain, base: base);
    expect(span.children, isNull);
    expect(span.text, 'hello world');
  });
}
