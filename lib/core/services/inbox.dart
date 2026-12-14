import 'dart:convert';

import '../models/automation.dart';

/// Items the agent, a schedule or a background agent leaves for the user.
class InboxStore {
  final List<InboxItem> items = [];
  static const int maxItems = 200;

  void load(Map<String, dynamic>? json) {
    items.clear();
    final raw = json?['items'];
    if (raw is List) {
      for (final entry in raw) {
        if (entry is Map) {
          items.add(InboxItem.fromJson(entry.cast<String, dynamic>()));
        }
      }
    }
    items.sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  Map<String, dynamic> toJson() => {
        'items': items.map((i) => i.toJson()).toList(),
      };

  int get unread => items.where((i) => !i.read).length;

  InboxItem add({
    required String title,
    String body = '',
    String kind = 'note',
    String source = '',
  }) {
    final item = InboxItem(
      id: 'inb_${DateTime.now().microsecondsSinceEpoch}',
      title: title.trim().isEmpty ? 'Untitled' : title.trim(),
      body: body,
      kind: kind,
      source: source,
      createdAt: DateTime.now().toUtc(),
    );
    items.insert(0, item);
    if (items.length > maxItems) items.removeLast();
    return item;
  }

  void markRead(String id) {
    final index = items.indexWhere((i) => i.id == id);
    if (index >= 0) items[index] = items[index].copyWith(read: true);
  }

  void markAllRead() {
    for (var i = 0; i < items.length; i++) {
      items[i] = items[i].copyWith(read: true);
    }
  }

  bool remove(String id) {
    final before = items.length;
    items.removeWhere((i) => i.id == id);
    return items.length < before;
  }

  String describe() {
    if (items.isEmpty) return 'Inbox is empty.';
    final buffer = StringBuffer();
    for (final item in items.take(30)) {
      buffer.writeln(
        '- ${item.read ? 'read' : 'unread'} · ${item.kind} · ${item.title}'
        '${item.body.isEmpty ? '' : ': ${item.body.split('\n').first}'}',
      );
    }
    return buffer.toString().trimRight();
  }

  String encodeJson() => jsonEncode(toJson());
}
