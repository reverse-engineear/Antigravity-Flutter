// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'automation.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

_PermissionGrant _$PermissionGrantFromJson(Map<String, dynamic> json) =>
    _PermissionGrant(
      id: json['id'] as String,
      scope: json['scope'] as String,
      label: json['label'] as String,
      decision: json['decision'] as String? ?? 'allow',
      persistent: json['persistent'] as bool? ?? true,
      workspace: json['workspace'] as String? ?? '',
      createdAt: DateTime.parse(json['createdAt'] as String),
      expiresAt: json['expiresAt'] == null
          ? null
          : DateTime.parse(json['expiresAt'] as String),
    );

Map<String, dynamic> _$PermissionGrantToJson(_PermissionGrant instance) =>
    <String, dynamic>{
      'id': instance.id,
      'scope': instance.scope,
      'label': instance.label,
      'decision': instance.decision,
      'persistent': instance.persistent,
      'workspace': instance.workspace,
      'createdAt': instance.createdAt.toIso8601String(),
      'expiresAt': instance.expiresAt?.toIso8601String(),
    };

_ScheduleItem _$ScheduleItemFromJson(Map<String, dynamic> json) =>
    _ScheduleItem(
      id: json['id'] as String,
      prompt: json['prompt'] as String,
      title: json['title'] as String? ?? '',
      recurrence: json['recurrence'] as String? ?? 'once',
      nextRun: DateTime.parse(json['nextRun'] as String),
      enabled: json['enabled'] as bool? ?? true,
      conversationId: json['conversationId'] as String? ?? '',
      createdAt: DateTime.parse(json['createdAt'] as String),
      runs: (json['runs'] as num?)?.toInt() ?? 0,
      lastStatus: json['lastStatus'] as String? ?? '',
    );

Map<String, dynamic> _$ScheduleItemToJson(_ScheduleItem instance) =>
    <String, dynamic>{
      'id': instance.id,
      'prompt': instance.prompt,
      'title': instance.title,
      'recurrence': instance.recurrence,
      'nextRun': instance.nextRun.toIso8601String(),
      'enabled': instance.enabled,
      'conversationId': instance.conversationId,
      'createdAt': instance.createdAt.toIso8601String(),
      'runs': instance.runs,
      'lastStatus': instance.lastStatus,
    };

_MemoryEntry _$MemoryEntryFromJson(Map<String, dynamic> json) => _MemoryEntry(
  id: json['id'] as String,
  text: json['text'] as String,
  scope: json['scope'] as String? ?? 'workspace',
  tags:
      (json['tags'] as List<dynamic>?)?.map((e) => e as String).toList() ??
      const <String>[],
  createdAt: DateTime.parse(json['createdAt'] as String),
  updatedAt: DateTime.parse(json['updatedAt'] as String),
  uses: (json['uses'] as num?)?.toInt() ?? 0,
);

Map<String, dynamic> _$MemoryEntryToJson(_MemoryEntry instance) =>
    <String, dynamic>{
      'id': instance.id,
      'text': instance.text,
      'scope': instance.scope,
      'tags': instance.tags,
      'createdAt': instance.createdAt.toIso8601String(),
      'updatedAt': instance.updatedAt.toIso8601String(),
      'uses': instance.uses,
    };

_InboxItem _$InboxItemFromJson(Map<String, dynamic> json) => _InboxItem(
  id: json['id'] as String,
  title: json['title'] as String,
  body: json['body'] as String? ?? '',
  kind: json['kind'] as String? ?? 'note',
  source: json['source'] as String? ?? '',
  read: json['read'] as bool? ?? false,
  createdAt: DateTime.parse(json['createdAt'] as String),
);

Map<String, dynamic> _$InboxItemToJson(_InboxItem instance) =>
    <String, dynamic>{
      'id': instance.id,
      'title': instance.title,
      'body': instance.body,
      'kind': instance.kind,
      'source': instance.source,
      'read': instance.read,
      'createdAt': instance.createdAt.toIso8601String(),
    };
