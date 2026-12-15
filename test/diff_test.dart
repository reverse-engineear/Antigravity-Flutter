import 'package:antigravity_flutter/core/services/diff.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('unifiedDiff', () {
    test('identical text produces no output', () {
      expect(unifiedDiff('a\nb\n', 'a\nb\n'), '');
    });

    test('marks removed and added lines with context', () {
      const before = 'one\ntwo\nthree\nfour\nfive\n';
      const after = 'one\ntwo\nTHREE\nfour\nfive\n';
      final diff = unifiedDiff(before, after, label: 'lib/a.txt');
      expect(diff, startsWith('--- a/lib/a.txt\n+++ b/lib/a.txt\n'));
      expect(diff, contains('@@ -1,6 +1,6 @@'));
      expect(diff, contains('- three'));
      expect(diff, contains('+ THREE'));
      expect(diff, contains('  one'));
      expect(diff, contains('  five'));
    });

    test('limits context to three lines on each side', () {
      final before = List.generate(20, (i) => 'line $i').join('\n');
      final after = before.replaceFirst('line 10', 'line ten');
      final diff = unifiedDiff('$before\n', '$after\n');
      final contextLines = diff
          .split('\n')
          .where((line) => line.startsWith('  '))
          .toList();
      expect(contextLines, hasLength(6));
      expect(diff, contains('@@ -8,7 +8,7 @@'));
      expect(diff, contains('- line 10'));
      expect(diff, contains('+ line ten'));
      expect(diff, isNot(contains('line 0')));
      expect(diff, isNot(contains('line 19')));
    });

    test('handles pure insertions and deletions at the edges', () {
      final insertion = unifiedDiff('a\n', 'a\nb\n');
      expect(insertion, contains('+ b'));
      expect(insertion, contains('  a'));

      final deletion = unifiedDiff('a\nb\n', 'a\n');
      expect(deletion, contains('- b'));

      expect(unifiedDiff('a\n', 'a\nb\nc\n'), contains('+ c'));
      expect(diffStat('a\n', 'a\nb\nc\n'), (added: 2, removed: 0));
    });

    test('diffStat counts changed lines only', () {
      expect(diffStat('a\nb\n', 'a\nb\n'), (added: 0, removed: 0));
      expect(diffStat('a\nb\nc\n', 'a\nx\ny\nc\n'), (added: 2, removed: 1));
      expect(diffStat('', 'x\n'), (added: 1, removed: 0));
    });
  });
}
