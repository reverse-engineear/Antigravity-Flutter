// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'backend_models.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

_RustBackendInfo _$RustBackendInfoFromJson(Map<String, dynamic> json) =>
    _RustBackendInfo(
      name: json['name'] as String,
      version: json['version'] as String,
      protocol: (json['protocol'] as num?)?.toInt() ?? 1,
      platform: json['platform'] as String? ?? '',
      arch: json['arch'] as String? ?? '',
      methods:
          (json['methods'] as List<dynamic>?)
              ?.map((e) => e as String)
              .toList() ??
          const <String>[],
    );

Map<String, dynamic> _$RustBackendInfoToJson(_RustBackendInfo instance) =>
    <String, dynamic>{
      'name': instance.name,
      'version': instance.version,
      'protocol': instance.protocol,
      'platform': instance.platform,
      'arch': instance.arch,
      'methods': instance.methods,
    };

_BackendReadResult _$BackendReadResultFromJson(Map<String, dynamic> json) =>
    _BackendReadResult(
      path: json['path'] as String,
      relativePath: json['relativePath'] as String? ?? '',
      content: json['content'] as String? ?? '',
      bytes: (json['bytes'] as num?)?.toInt() ?? 0,
      isBinary: json['isBinary'] as bool? ?? false,
      truncated: json['truncated'] as bool? ?? false,
    );

Map<String, dynamic> _$BackendReadResultToJson(_BackendReadResult instance) =>
    <String, dynamic>{
      'path': instance.path,
      'relativePath': instance.relativePath,
      'content': instance.content,
      'bytes': instance.bytes,
      'isBinary': instance.isBinary,
      'truncated': instance.truncated,
    };

_BackendWriteResult _$BackendWriteResultFromJson(Map<String, dynamic> json) =>
    _BackendWriteResult(
      path: json['path'] as String,
      relativePath: json['relativePath'] as String? ?? '',
      created: json['created'] as bool? ?? false,
      bytes: (json['bytes'] as num?)?.toInt() ?? 0,
    );

Map<String, dynamic> _$BackendWriteResultToJson(_BackendWriteResult instance) =>
    <String, dynamic>{
      'path': instance.path,
      'relativePath': instance.relativePath,
      'created': instance.created,
      'bytes': instance.bytes,
    };

_BackendEditResult _$BackendEditResultFromJson(Map<String, dynamic> json) =>
    _BackendEditResult(
      path: json['path'] as String,
      relativePath: json['relativePath'] as String? ?? '',
      changed: json['changed'] as bool? ?? false,
      replacements: (json['replacements'] as num?)?.toInt() ?? 0,
      diff: json['diff'] as String? ?? '',
    );

Map<String, dynamic> _$BackendEditResultToJson(_BackendEditResult instance) =>
    <String, dynamic>{
      'path': instance.path,
      'relativePath': instance.relativePath,
      'changed': instance.changed,
      'replacements': instance.replacements,
      'diff': instance.diff,
    };

_BackendListEntry _$BackendListEntryFromJson(Map<String, dynamic> json) =>
    _BackendListEntry(
      name: json['name'] as String,
      path: json['path'] as String,
      isDir: json['isDir'] as bool? ?? false,
      size: (json['size'] as num?)?.toInt() ?? 0,
    );

Map<String, dynamic> _$BackendListEntryToJson(_BackendListEntry instance) =>
    <String, dynamic>{
      'name': instance.name,
      'path': instance.path,
      'isDir': instance.isDir,
      'size': instance.size,
    };

_BackendListResult _$BackendListResultFromJson(Map<String, dynamic> json) =>
    _BackendListResult(
      path: json['path'] as String? ?? '',
      entries:
          (json['entries'] as List<dynamic>?)
              ?.map((e) => BackendListEntry.fromJson(e as Map<String, dynamic>))
              .toList() ??
          const <BackendListEntry>[],
      total: (json['total'] as num?)?.toInt() ?? 0,
      truncated: json['truncated'] as bool? ?? false,
    );

Map<String, dynamic> _$BackendListResultToJson(_BackendListResult instance) =>
    <String, dynamic>{
      'path': instance.path,
      'entries': instance.entries,
      'total': instance.total,
      'truncated': instance.truncated,
    };

_BackendSearchMatch _$BackendSearchMatchFromJson(Map<String, dynamic> json) =>
    _BackendSearchMatch(
      path: json['path'] as String,
      line: (json['line'] as num).toInt(),
      column: (json['column'] as num).toInt(),
      preview: json['preview'] as String? ?? '',
    );

Map<String, dynamic> _$BackendSearchMatchToJson(_BackendSearchMatch instance) =>
    <String, dynamic>{
      'path': instance.path,
      'line': instance.line,
      'column': instance.column,
      'preview': instance.preview,
    };

_BackendSearchResult _$BackendSearchResultFromJson(Map<String, dynamic> json) =>
    _BackendSearchResult(
      matches:
          (json['matches'] as List<dynamic>?)
              ?.map(
                (e) => BackendSearchMatch.fromJson(e as Map<String, dynamic>),
              )
              .toList() ??
          const <BackendSearchMatch>[],
      truncated: json['truncated'] as bool? ?? false,
      count: (json['count'] as num?)?.toInt() ?? 0,
    );

Map<String, dynamic> _$BackendSearchResultToJson(
  _BackendSearchResult instance,
) => <String, dynamic>{
  'matches': instance.matches,
  'truncated': instance.truncated,
  'count': instance.count,
};

_BackendCommandResult _$BackendCommandResultFromJson(
  Map<String, dynamic> json,
) => _BackendCommandResult(
  exitCode: (json['exitCode'] as num?)?.toInt(),
  stdout: json['stdout'] as String? ?? '',
  stderr: json['stderr'] as String? ?? '',
  durationMs: (json['durationMs'] as num?)?.toInt() ?? 0,
  timedOut: json['timedOut'] as bool? ?? false,
  truncated: json['truncated'] as bool? ?? false,
  cwd: json['cwd'] as String? ?? '',
);

Map<String, dynamic> _$BackendCommandResultToJson(
  _BackendCommandResult instance,
) => <String, dynamic>{
  'exitCode': instance.exitCode,
  'stdout': instance.stdout,
  'stderr': instance.stderr,
  'durationMs': instance.durationMs,
  'timedOut': instance.timedOut,
  'truncated': instance.truncated,
  'cwd': instance.cwd,
};
