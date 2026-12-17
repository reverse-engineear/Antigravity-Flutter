import 'dart:convert';

import '../models/automation.dart';

/// Parses either an ISO timestamp or a relative delay such as `10m`, `2h`,
/// `3d`. Returns null when the text cannot be understood.
DateTime? parseWhen(String raw, {DateTime? now}) {
  final text = raw.trim();
  if (text.isEmpty) return null;
  final base = now ?? DateTime.now();
  final iso = DateTime.tryParse(text);
  if (iso != null) return iso.toUtc();
  final match = RegExp(r'^(\d+(?:\.\d+)?)\s*(s|m|h|d|w)$')
      .firstMatch(text.toLowerCase());
  if (match == null) return null;
  final value = double.parse(match.group(1)!);
  final unit = match.group(2)!;
  final duration = switch (unit) {
    's' => Duration(seconds: value.round()),
    'm' => Duration(minutes: value.round()),
    'h' => Duration(hours: value.round()),
    'd' => Duration(days: value.round()),
    _ => Duration(days: (value * 7).round()),
  };
  return base.add(duration).toUtc();
}

class ScheduleStore {
  final List<ScheduleItem> items = [];

  void load(Map<String, dynamic>? json) {
    items.clear();
    final raw = json?['items'];
    if (raw is List) {
      for (final entry in raw) {
        if (entry is Map) {
          items.add(ScheduleItem.fromJson(entry.cast<String, dynamic>()));
        }
      }
    }
    items.sort((a, b) => a.nextRun.compareTo(b.nextRun));
  }

  Map<String, dynamic> toJson() => {
        'items': items.map((i) => i.toJson()).toList(),
      };

  ScheduleItem add({
    required String prompt,
    required DateTime when,
    String title = '',
    String recurrence = 'once',
    String conversationId = '',
    DateTime? now,
  }) {
    final at = now ?? DateTime.now();
    final item = ScheduleItem(
      id: 'sch_${at.microsecondsSinceEpoch}_${items.length}',
      prompt: prompt,
      title: title,
      recurrence: recurrence,
      nextRun: when.toUtc(),
      conversationId: conversationId,
      createdAt: at.toUtc(),
    );
    items.add(item);
    items.sort((a, b) => a.nextRun.compareTo(b.nextRun));
    return item;
  }

  bool remove(String id) {
    final before = items.length;
    items.removeWhere((i) => i.id == id);
    return items.length < before;
  }

  void setEnabled(String id, bool enabled) {
    final index = items.indexWhere((i) => i.id == id);
    if (index < 0) return;
    items[index] = items[index].copyWith(enabled: enabled);
  }

  /// Returns the schedules that should fire now. Recurring items are advanced
  /// and kept; one-offs are removed. The returned list is what the runner
  /// enqueues as prompts.
  List<ScheduleItem> due({DateTime? now}) {
    final at = (now ?? DateTime.now()).toUtc();
    final fired = <ScheduleItem>[];
    for (final item in List<ScheduleItem>.from(items)) {
      if (!item.enabled || item.nextRun.isAfter(at)) continue;
      fired.add(item);
      if (item.recurring) {
        final index = items.indexOf(item);
        var next = item.advance(item.nextRun);
        while (next.isBefore(at)) {
          next = item.advance(next);
        }
        items[index] = item.copyWith(
          nextRun: next,
          runs: item.runs + 1,
          lastStatus: 'fired',
        );
      } else {
        items.remove(item);
      }
    }
    items.sort((a, b) => a.nextRun.compareTo(b.nextRun));
    return fired;
  }

  String describe() {
    if (items.isEmpty) return 'No scheduled prompts.';
    final buffer = StringBuffer();
    for (final item in items) {
      buffer.writeln(
        '- ${item.id}  ${item.whenLabel}  ${item.recurrence}  '
        '${item.enabled ? 'on' : 'paused'}  '
        '${item.title.isEmpty ? item.prompt : item.title}',
      );
    }
    return buffer.toString().trimRight();
  }

  String encodeJson() => jsonEncode(toJson());
}
