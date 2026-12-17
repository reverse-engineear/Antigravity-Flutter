import 'package:flutter_test/flutter_test.dart';

import 'package:antigravity_flutter/core/models/models.dart';
import 'package:antigravity_flutter/core/services/tool_order.dart';

ToolCallRecord call(String id, [String name = 'read_file']) =>
    ToolCallRecord(id: id, name: name, args: const {'path': 'a'});

void main() {
  test('keeps the model order and drops a repeated id', () {
    final ordered = orderToolCalls([
      call('a', 'write_file'),
      call('b'),
      call('a', 'write_file'),
      call('c'),
    ]);
    expect(ordered.unique.map((c) => c.id), ['a', 'b', 'c']);
    expect(ordered.duplicates.map((c) => c.id), ['a']);
    expect(ordered.duplicates.single.name, 'write_file');
  });

  test('the first instance is the one that runs', () {
    final first = ToolCallRecord(
      id: 'x',
      name: 'run_command',
      args: {'CommandLine': 'echo first'},
    );
    final second = ToolCallRecord(
      id: 'x',
      name: 'run_command',
      args: {'CommandLine': 'echo second'},
    );
    final ordered = orderToolCalls([first, second]);
    expect(ordered.unique.single.args['CommandLine'], 'echo first');
  });

  test('empty ids are never treated as duplicates', () {
    final ordered = orderToolCalls([call(''), call(''), call('')]);
    expect(ordered.unique, hasLength(3));
    expect(ordered.duplicates, isEmpty);
  });

  test('an already ordered list is unchanged', () {
    final ordered = orderToolCalls([call('1'), call('2')]);
    expect(ordered.unique.map((c) => c.id), ['1', '2']);
    expect(ordered.isEmpty, isFalse);
  });

  test('all duplicates still execute the first copy', () {
    final ordered = orderToolCalls([call('dup'), call('dup'), call('dup')]);
    expect(ordered.unique, hasLength(1));
    expect(ordered.duplicates, hasLength(2));
  });
}
