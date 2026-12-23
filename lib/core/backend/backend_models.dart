import 'package:freezed_annotation/freezed_annotation.dart';

part 'backend_models.freezed.dart';
part 'backend_models.g.dart';

@freezed
abstract class RustBackendInfo with _$RustBackendInfo {
  const factory RustBackendInfo({
    required String name,
    required String version,
    @Default(1) int protocol,
    @Default('') String platform,
    @Default('') String arch,
    @Default(<String>[]) List<String> methods,
  }) = _RustBackendInfo;

  factory RustBackendInfo.fromJson(Map<String, dynamic> json) =>
      _$RustBackendInfoFromJson(json);
}

@freezed
abstract class BackendReadResult with _$BackendReadResult {
  const factory BackendReadResult({
    required String path,
    @Default('') String relativePath,
    @Default('') String content,
    @Default(0) int bytes,
    @Default(false) bool isBinary,
    @Default(false) bool truncated,
  }) = _BackendReadResult;

  factory BackendReadResult.fromJson(Map<String, dynamic> json) =>
      _$BackendReadResultFromJson(json);
}

@freezed
abstract class BackendWriteResult with _$BackendWriteResult {
  const factory BackendWriteResult({
    required String path,
    @Default('') String relativePath,
    @Default(false) bool created,
    @Default(0) int bytes,
  }) = _BackendWriteResult;

  factory BackendWriteResult.fromJson(Map<String, dynamic> json) =>
      _$BackendWriteResultFromJson(json);
}

@freezed
abstract class BackendEditResult with _$BackendEditResult {
  const factory BackendEditResult({
    required String path,
    @Default('') String relativePath,
    @Default(false) bool changed,
    @Default(0) int replacements,
    @Default('') String diff,
  }) = _BackendEditResult;

  factory BackendEditResult.fromJson(Map<String, dynamic> json) =>
      _$BackendEditResultFromJson(json);
}

@freezed
abstract class BackendListEntry with _$BackendListEntry {
  const factory BackendListEntry({
    required String name,
    required String path,
    @Default(false) bool isDir,
    @Default(0) int size,
  }) = _BackendListEntry;

  factory BackendListEntry.fromJson(Map<String, dynamic> json) =>
      _$BackendListEntryFromJson(json);
}

@freezed
abstract class BackendListResult with _$BackendListResult {
  const factory BackendListResult({
    @Default('') String path,
    @Default(<BackendListEntry>[]) List<BackendListEntry> entries,
    @Default(0) int total,
    @Default(false) bool truncated,
  }) = _BackendListResult;

  factory BackendListResult.fromJson(Map<String, dynamic> json) =>
      _$BackendListResultFromJson(json);
}

@freezed
abstract class BackendSearchMatch with _$BackendSearchMatch {
  const factory BackendSearchMatch({
    required String path,
    required int line,
    required int column,
    @Default('') String preview,
  }) = _BackendSearchMatch;

  factory BackendSearchMatch.fromJson(Map<String, dynamic> json) =>
      _$BackendSearchMatchFromJson(json);
}

@freezed
abstract class BackendSearchResult with _$BackendSearchResult {
  const factory BackendSearchResult({
    @Default(<BackendSearchMatch>[]) List<BackendSearchMatch> matches,
    @Default(false) bool truncated,
    @Default(0) int count,
  }) = _BackendSearchResult;

  factory BackendSearchResult.fromJson(Map<String, dynamic> json) =>
      _$BackendSearchResultFromJson(json);
}

@freezed
abstract class BackendCommandResult with _$BackendCommandResult {
  const factory BackendCommandResult({
    int? exitCode,
    @Default('') String stdout,
    @Default('') String stderr,
    @Default(0) int durationMs,
    @Default(false) bool timedOut,
    @Default(false) bool truncated,
    @Default('') String cwd,
  }) = _BackendCommandResult;

  factory BackendCommandResult.fromJson(Map<String, dynamic> json) =>
      _$BackendCommandResultFromJson(json);
}

@freezed
abstract class BackendStatus with _$BackendStatus {
  const factory BackendStatus({
    @Default(BackendPhase.stopped) BackendPhase phase,
    RustBackendInfo? info,
    String? executable,
    String? error,
  }) = _BackendStatus;

  const BackendStatus._();

  bool get isReady => phase == BackendPhase.ready;

  bool get isBusy =>
      phase == BackendPhase.starting || phase == BackendPhase.probing;
}

enum BackendPhase { stopped, starting, probing, ready, failed }

@freezed
abstract class WorkspaceSearchState with _$WorkspaceSearchState {
  const factory WorkspaceSearchState({
    @Default('') String query,
    @Default(<BackendSearchMatch>[]) List<BackendSearchMatch> matches,
    @Default(false) bool loading,
    @Default(false) bool truncated,
    @Default(false) bool searched,
    String? error,
  }) = _WorkspaceSearchState;
}
