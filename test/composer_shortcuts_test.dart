import 'package:antigravity_flutter/core/ui/common.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('double dash + > collapses to a single arrow, single stays intact', () {
    final controller = TextEditingController();
    controller.value = const TextEditingValue(
      text: 'a --> b',
      selection: TextSelection.collapsed(offset: 5),
    );
    applyArrowAutocorrect(controller);
    expect(controller.text, 'a -> b');
    expect(controller.selection.baseOffset, 4);

    controller.value = const TextEditingValue(
      text: 'a -> b',
      selection: TextSelection.collapsed(offset: 4),
    );
    applyArrowAutocorrect(controller);
    expect(controller.text, 'a -> b');

    controller.value = const TextEditingValue(
      text: 'plain >',
      selection: TextSelection.collapsed(offset: 7),
    );
    applyArrowAutocorrect(controller);
    expect(controller.text, 'plain >');
  });
}
