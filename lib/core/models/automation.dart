import 'package:freezed_annotation/freezed_annotation.dart';

part 'automation.freezed.dart';
part 'automation.g.dart';

/// Durable permission grant for one capability scope. Immutable so the
/// permission panel and the agent loop can never observe a half-updated grant.
@freezed
abstract class PermissionGrant with _$PermissionGrant {
  const factory PermissionGrant({
    required String id,
    required String scope,
    required String label,
    @Default('allow') String decision,
    @Default(true) bool persistent,
    @Default('') String workspace,
    required DateTime createdAt,
    DateTime? expiresAt,
  }) = _PermissionGrant;

  factory PermissionGrant.fromJson(Map<String, dynamic> json) =>
      _$PermissionGrantFromJson(json);

  const PermissionGrant._();

  bool get active =>
      expiresAt == null || expiresAt!.isAfter(DateTime.now().toUtc());

  /// `fs.write:/a` covers `fs.write:/a/b`; a trailing `*` is a prefix match.
  bool matches(String query) {
    final q = query.trim();
    if (q.isEmpty || scope == q) return true;
    if (scope.endsWith('*')) {
      return q.startsWith(scope.substring(0, scope.length - 1));
    }
    return q.startsWith('$scope/');
  }
}

/// One-off or repeating agent prompt.
@freezed
abstract class ScheduleItem with _$ScheduleItem {
  const factory ScheduleItem({
    required String id,
    required String prompt,
    @Default('') String title,
    @Default('once') String recurrence,
    required DateTime nextRun,
    @Default(true) bool enabled,
    @Default('') String conversationId,
    required DateTime createdAt,
    @Default(0) int runs,
    @Default('') String lastStatus,
  }) = _ScheduleItem;

  factory ScheduleItem.fromJson(Map<String, dynamic> json) =>
      _$ScheduleItemFromJson(json);

  const ScheduleItem._();

  bool get recurring => recurrence != 'once';

  /// Fixed-interval advance keeps the arithmetic deterministic and testable.
  DateTime advance(DateTime from) => switch (recurrence) {
        'hourly' => from.add(const Duration(hours: 1)),
        'daily' => from.add(const Duration(days: 1)),
        'weekly' => from.add(const Duration(days: 7)),
        _ => from,
      };

  String get whenLabel {
    final local = nextRun.toLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${local.year}-${two(local.month)}-${two(local.day)} '
        '${two(local.hour)}:${two(local.minute)}';
  }
}

/// A long-lived fact recalled across conversations.
@freezed
abstract class MemoryEntry with _$MemoryEntry {
  const factory MemoryEntry({
    required String id,
    required String text,
    @Default('workspace') String scope,
    @Default(<String>[]) List<String> tags,
    required DateTime createdAt,
    required DateTime updatedAt,
    @Default(0) int uses,
  }) = _MemoryEntry;

  factory MemoryEntry.fromJson(Map<String, dynamic> json) =>
      _$MemoryEntryFromJson(json);

  const MemoryEntry._();
}

/// A note, result or alert left for the user.
@freezed
abstract class InboxItem with _$InboxItem {
  const factory InboxItem({
    required String id,
    required String title,
    @Default('') String body,
    @Default('note') String kind,
    @Default('') String source,
    @Default(false) bool read,
    required DateTime createdAt,
  }) = _InboxItem;

  factory InboxItem.fromJson(Map<String, dynamic> json) =>
      _$InboxItemFromJson(json);

  const InboxItem._();
}
