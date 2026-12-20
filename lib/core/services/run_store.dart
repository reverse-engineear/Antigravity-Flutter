/// Crash-recovery journal for agent runs.
///
/// A turn can span dozens of tool calls and several minutes. The conversation
/// is persisted separately; this file records the *execution* state — which
/// step was running, which tools had started and finished, and which
/// conversation it belonged to — so a restart can tell the difference between
/// "finished" and "the process died mid-command".
///
/// Recovery is never automatic. A run found in `running` state at startup is
/// marked `interrupted`, and the UI offers resume / retry / discard. A tool
/// that was mid-flight is marked `interrupted` and is never re-executed by the
/// resume path: re-running an arbitrary command after a crash is exactly how a
/// half-applied migration becomes a double-applied one.
library;

import 'dart:convert';

import './redact.dart';
import './storage.dart';

class RunToolRecord {
  final String id;
  final String name;
  final String argsSummary;
  String status;
  DateTime? startedAt;
  DateTime? endedAt;
  String output;

  RunToolRecord({
    required this.id,
    required this.name,
    this.argsSummary = '',
    this.status = 'pending',
    this.startedAt,
    this.endedAt,
    this.output = '',
  });

  /// Pending, in flight, or cut off by a crash. Only `done` and `failed` are
  /// terminal; `interrupted` still counts because the effect may be partial.
  bool get unfinished =>
      status != 'done' && status != 'failed' && status != 'denied';

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'args': argsSummary,
        'status': status,
        'startedAt': startedAt?.toIso8601String(),
        'endedAt': endedAt?.toIso8601String(),
        'output': output,
      };

  factory RunToolRecord.fromJson(Map<String, dynamic> json) => RunToolRecord(
        id: json['id']?.toString() ?? '',
        name: json['name']?.toString() ?? '',
        argsSummary: json['args']?.toString() ?? '',
        status: json['status']?.toString() ?? 'unknown',
        startedAt: DateTime.tryParse(json['startedAt']?.toString() ?? ''),
        endedAt: DateTime.tryParse(json['endedAt']?.toString() ?? ''),
        output: json['output']?.toString() ?? '',
      );
}

class RunSnapshot {
  final String id;
  final String conversationId;
  final String workspace;
  String modelLabel;
  final String lastUserText;
  final int messageIndex;
  final DateTime startedAt;
  DateTime updatedAt;
  String status;
  int step;
  String stage;
  final List<RunToolRecord> tools;
  final List<String> checkpointIds;

  RunSnapshot({
    required this.id,
    required this.conversationId,
    required this.workspace,
    required this.modelLabel,
    required this.lastUserText,
    required this.messageIndex,
    required this.startedAt,
    DateTime? updatedAt,
    this.status = 'running',
    this.step = 0,
    this.stage = '',
    List<RunToolRecord>? tools,
    List<String>? checkpointIds,
  })  : updatedAt = updatedAt ?? startedAt,
        tools = tools ?? [],
        checkpointIds = checkpointIds ?? [];

  bool get interrupted => status == 'interrupted';
  bool get active => status == 'running';

  int get completedTools =>
      tools.where((tool) => tool.status == 'done' || tool.status == 'failed')
          .length;

  RunToolRecord? get unfinishedTool {
    for (final tool in tools.reversed) {
      if (tool.unfinished) return tool;
    }
    return null;
  }

  List<RunToolRecord> get unfinishedTools =>
      tools.where((tool) => tool.unfinished).toList();

  Map<String, dynamic> toJson() => {
        'id': id,
        'conversationId': conversationId,
        'workspace': workspace,
        'modelLabel': modelLabel,
        'lastUserText': lastUserText,
        'messageIndex': messageIndex,
        'startedAt': startedAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
        'status': status,
        'step': step,
        'stage': stage,
        'tools': tools.map((tool) => tool.toJson()).toList(),
        'checkpointIds': checkpointIds,
      };

  factory RunSnapshot.fromJson(Map<String, dynamic> json) => RunSnapshot(
        id: json['id']?.toString() ?? '',
        conversationId: json['conversationId']?.toString() ?? '',
        workspace: json['workspace']?.toString() ?? '',
        modelLabel: json['modelLabel']?.toString() ?? '',
        lastUserText: json['lastUserText']?.toString() ?? '',
        messageIndex: (json['messageIndex'] as num?)?.toInt() ?? 0,
        startedAt:
            DateTime.tryParse(json['startedAt']?.toString() ?? '') ??
                DateTime.now(),
        updatedAt: DateTime.tryParse(json['updatedAt']?.toString() ?? ''),
        status: json['status']?.toString() ?? 'interrupted',
        step: (json['step'] as num?)?.toInt() ?? 0,
        stage: json['stage']?.toString() ?? '',
        tools: (json['tools'] as List?)
                ?.map((e) =>
                    RunToolRecord.fromJson((e as Map).cast<String, dynamic>()))
                .toList() ??
            [],
        checkpointIds: (json['checkpointIds'] as List?)
                ?.map((e) => '$e')
                .toList() ??
            [],
      );

  String get summary {
    final tool = unfinishedTool;
    if (tool != null) {
      return 'Interrupted while running ${tool.name}'
          '${tool.argsSummary.isEmpty ? '' : ': ${tool.argsSummary}'}';
    }
    return 'Interrupted at step ${step + 1}${stage.isEmpty ? '' : ' ($stage)'}';
  }
}

class RunStore {
  final Storage storage;
  Redactor? redactor;
  final Map<String, RunSnapshot> _runs = {};
  bool loaded = false;

  static const int maxRuns = 20;
  static const String fileName = 'runs.json';

  RunStore(this.storage, {this.redactor});

  List<RunSnapshot> get runs => _runs.values.toList()
    ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

  /// The newest run that a crash left unfinished.
  RunSnapshot? get interrupted {
    for (final run in runs) {
      if (run.interrupted) return run;
    }
    return null;
  }

  List<RunSnapshot> get interruptedRuns =>
      runs.where((run) => run.interrupted).toList();

  Future<void> load() async {
    if (loaded) return;
    loaded = true;
    // A crash during the atomic rename can leave the primary file truncated on
    // filesystems where rename is not atomic. The previous journal is the
    // better recovery source than "no runs".
    final json = await storage.readJson(fileName) ??
        await storage.readJson('$fileName.bak');
    if (json == null) return;
    for (final raw in (json['runs'] as List?) ?? const []) {
      if (raw is! Map) continue;
      final run = RunSnapshot.fromJson(raw.cast<String, dynamic>());
      if (run.id.isEmpty) continue;
      if (run.status == 'running') {
        // The process died before the run finished. Anything mid-flight is
        // marked so the resume path does not replay it.
        run.status = 'interrupted';
        for (final tool in run.tools) {
          if (tool.unfinished) {
            tool.status = 'interrupted';
            tool.endedAt ??= DateTime.now();
          }
        }
        // Keep the persisted `updatedAt`: stamping "now" on every load would
        // reshuffle the recovery ordering, since runs are sorted by it.
      }
      _runs[run.id] = run;
    }
  }

  RunSnapshot begin({
    required String conversationId,
    required String workspace,
    required String modelLabel,
    required String lastUserText,
    required int messageIndex,
  }) {
    final now = DateTime.now();
    var id = 'run_${now.microsecondsSinceEpoch}';
    // Clock resolution can be coarse enough for back-to-back runs to share a
    // timestamp (notably on Windows); never let a new run overwrite an older
    // one in the journal.
    var suffix = 1;
    while (_runs.containsKey(id)) {
      id = 'run_${now.microsecondsSinceEpoch}_${suffix++}';
    }
    final run = RunSnapshot(
      id: id,
      conversationId: conversationId,
      workspace: workspace,
      modelLabel: modelLabel,
      lastUserText: _redact(_clip(lastUserText, 4000)),
      messageIndex: messageIndex,
      startedAt: now,
    );
    _runs[run.id] = run;
    _prune();
    return run;
  }

  RunToolRecord noteToolStart(
    RunSnapshot run,
    String callId,
    String name,
    Map<String, dynamic> args,
  ) {
    final record = RunToolRecord(
      id: callId,
      name: name,
      argsSummary: _redact(_clip(_json(args), 400)),
      status: 'running',
      startedAt: DateTime.now(),
    );
    run.tools.add(record);
    run.stage = name;
    touch(run);
    return record;
  }

  void noteToolEnd(
    RunSnapshot run,
    String callId, {
    required String status,
    String output = '',
  }) {
    for (final tool in run.tools.reversed) {
      if (tool.id == callId) {
        tool
          ..status = status
          ..output = _redact(_clip(output, 800))
          ..endedAt = DateTime.now();
        break;
      }
    }
    touch(run);
  }

  void touch(RunSnapshot run) {
    run.updatedAt = DateTime.now();
  }

  Future<void> finish(RunSnapshot run, {required String status}) async {
    run
      ..status = status
      ..updatedAt = DateTime.now();
    for (final tool in run.tools) {
      if (tool.unfinished) {
        tool.status = 'interrupted';
        tool.endedAt ??= DateTime.now();
      }
    }
    _prune();
    await save();
  }

  Future<void> remove(String id) async {
    _runs.remove(id);
    await save();
  }

  Future<void> clearFinished() async {
    _runs.removeWhere((_, run) => run.status != 'running');
    await save();
  }

  void _prune() {
    final ordered = runs;
    if (ordered.length <= maxRuns) return;
    for (final run in ordered.sublist(maxRuns)) {
      _runs.remove(run.id);
    }
  }

  Future<void> save() async {
    await storage.writeJsonAtomic(fileName, {
      'runs': runs.map((run) => run.toJson()).toList(),
    });
  }

  String _redact(String value) => redactor?.redact(value) ?? value;

  String _clip(String value, int limit) =>
      value.length <= limit ? value : '${value.substring(0, limit)}…';

  String _json(Map<String, dynamic> args) {
    try {
      return jsonEncode(args);
    } catch (_) {
      return args.toString();
    }
  }
}
