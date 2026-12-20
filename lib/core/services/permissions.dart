import 'dart:convert';
import 'dart:io';

import '../models/automation.dart';
import 'redact.dart';

/// Credentials and home paths never reach the persisted audit trail verbatim.
String sanitizeAuditText(String value) {
  var text = redactSecrets(value);
  final home =
      Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'] ?? '';
  if (home.length > 1) text = text.replaceAll(home, '~');
  return text;
}

/// One structured entry in the permission audit trail: what was asked, which
/// policy answered, and whether it was allowed or denied.
class AuditEvent {
  final DateTime time;
  final String tool;
  final String scope;
  final String action;
  final String source;
  final String reason;
  final String conversationId;

  const AuditEvent({
    required this.time,
    required this.tool,
    required this.scope,
    required this.action,
    this.source = '',
    this.reason = '',
    this.conversationId = '',
  });

  Map<String, dynamic> toJson() => {
    'time': time.toUtc().toIso8601String(),
    'tool': tool,
    'scope': scope,
    'action': action,
    'source': source,
    'reason': reason,
    'conversationId': conversationId,
  };

  factory AuditEvent.fromJson(Map<String, dynamic> json) => AuditEvent(
    time:
        DateTime.tryParse('${json['time']}')?.toUtc() ??
        DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
    tool: '${json['tool'] ?? ''}',
    scope: '${json['scope'] ?? ''}',
    action: '${json['action'] ?? ''}',
    source: '${json['source'] ?? ''}',
    reason: '${json['reason'] ?? ''}',
    conversationId: '${json['conversationId'] ?? ''}',
  );

  String get summary {
    final tag = action.toUpperCase();
    final where = scope.isEmpty
        ? tool
        : (tool.isEmpty ? scope : '$tool ($scope)');
    final why = reason.isEmpty ? '' : ' — $reason';
    final from = source.isEmpty ? '' : ' [$source]';
    return '$tag $where$from$why';
  }
}

/// Concrete permission scope for one tool call, e.g. `fs.write:/a/b.ts`,
/// `command:git`, `mcp:github`, `computer`.
String scopeForTool(String tool, Map<String, dynamic> args) {
  switch (tool) {
    case 'write_file':
    case 'edit_file':
    case 'sed':
      final path = args['path']?.toString() ?? args['file']?.toString() ?? '';
      return path.isEmpty ? 'fs.write' : 'fs.write:$path';
    case 'read_file':
    case 'view_file':
    case 'list_dir':
    case 'grep':
    case 'find':
      final path = args['path']?.toString() ?? args['file']?.toString() ?? '';
      return path.isEmpty ? 'fs.read' : 'fs.read:$path';
    case 'run_command':
      // The tool schema names this `CommandLine`; older callers used
      // `command`. Both map to the same per-binary scope so a stored grant for
      // `git` covers `git status` but not `npm`.
      final command =
          (args['CommandLine'] ?? args['command'])?.toString().trim() ?? '';
      final head = command.isEmpty ? '' : command.split(RegExp(r'\s+')).first;
      return head.isEmpty ? 'command' : 'command:$head';
    case 'spawn_subagent':
    case 'invoke_subagent':
      return 'agents';
    case 'search_web':
    case 'read_url_content':
    case 'web_fetch':
      return 'web';
    case 'generate_image':
      return 'image';
    case 'notebook_execution':
      return 'notebook';
    case 'run_workflow':
      return 'workflow';
    case 'computer':
    case 'computer_screenshot':
    case 'computer_click':
    case 'computer_type':
    case 'computer_key':
      return 'computer';
    default:
      if (tool.startsWith('mcp__')) {
        final parts = tool.split('__');
        return parts.length > 1 ? 'mcp:${parts[1]}' : 'mcp';
      }
      if (tool.startsWith('browser_')) return 'browser';
      if (tool.startsWith('computer_')) return 'computer';
      return tool;
  }
}

class PermissionDecision {
  final bool allowed;
  final bool remember;
  final String reason;

  const PermissionDecision(
    this.allowed, {
    this.remember = false,
    this.reason = '',
  });
}

/// In-memory grant store with JSON round-tripping through the shared Storage.
class PermissionStore {
  static const int maxTrail = 500;

  final List<PermissionGrant> grants = [];
  final List<String> audit = [];
  final List<AuditEvent> trail = [];

  void load(Map<String, dynamic>? json) {
    grants.clear();
    final raw = json?['grants'];
    if (raw is List) {
      for (final entry in raw) {
        if (entry is Map) {
          grants.add(PermissionGrant.fromJson(entry.cast<String, dynamic>()));
        }
      }
    }
    final legacy = json?['audit'];
    if (legacy is List) {
      audit
        ..clear()
        ..addAll(legacy.map((e) => e.toString()));
    }
    final events = json?['events'];
    trail.clear();
    if (events is List) {
      for (final entry in events) {
        if (entry is Map) {
          trail.add(AuditEvent.fromJson(entry.cast<String, dynamic>()));
        }
      }
    }
  }

  Map<String, dynamic> toJson() => {
    // Session grants (persistent: false) live only in this process.
    'grants': grants.where((g) => g.persistent).map((g) => g.toJson()).toList(),
    'audit': audit.take(200).toList(),
    'events': trail.take(maxTrail).map((e) => e.toJson()).toList(),
  };

  /// Records one structured decision. Fields are scrubbed of credentials and
  /// home paths before storage; the newest entry is first.
  AuditEvent record({
    required String tool,
    required String scope,
    required String action,
    String source = '',
    String reason = '',
    String conversationId = '',
  }) {
    final event = AuditEvent(
      time: DateTime.now().toUtc(),
      tool: sanitizeAuditText(tool),
      scope: sanitizeAuditText(scope),
      action: action,
      source: sanitizeAuditText(source),
      reason: sanitizeAuditText(reason),
      conversationId: conversationId,
    );
    trail.insert(0, event);
    if (trail.length > maxTrail) trail.removeRange(maxTrail, trail.length);
    return event;
  }

  String _normalizeWorkspace(String path) {
    var value = path.trim().replaceAll('\\', '/');
    while (value.length > 1 && value.endsWith('/')) {
      value = value.substring(0, value.length - 1);
    }
    return value;
  }

  /// [workspace] lets project-scoped grants match only their project. Grants
  /// with an empty workspace (session/always) match any workspace.
  PermissionGrant? lookup(String scope, {String workspace = ''}) {
    final target = _normalizeWorkspace(workspace);
    for (final grant in grants.reversed) {
      if (!grant.active || !grant.matches(scope)) continue;
      if (grant.workspace.isNotEmpty &&
          target.isNotEmpty &&
          _normalizeWorkspace(grant.workspace) != target) {
        continue;
      }
      return grant;
    }
    return null;
  }

  /// A stored decision wins; otherwise the caller decides whether to prompt.
  PermissionDecision? preauthorized(String scope, {String workspace = ''}) {
    final grant = lookup(scope, workspace: workspace);
    if (grant == null) return null;
    return PermissionDecision(
      grant.decision == 'allow',
      reason: 'Stored grant ${grant.scope}',
    );
  }

  void remember(
    String scope,
    String label,
    bool allowed, {
    bool persistent = true,
    String workspace = '',
  }) {
    grants.add(
      PermissionGrant(
        id: '${DateTime.now().microsecondsSinceEpoch}-${grants.length}',
        scope: scope,
        label: label,
        decision: allowed ? 'allow' : 'deny',
        persistent: persistent,
        workspace: persistent ? _normalizeWorkspace(workspace) : '',
        createdAt: DateTime.now().toUtc(),
      ),
    );
    if (grants.length > 200) grants.removeAt(0);
    audit.insert(0, '${allowed ? 'allow' : 'deny'} $scope · $label');
    if (audit.length > 200) audit.removeLast();
    record(
      tool: '',
      scope: scope,
      action: allowed ? 'allowed' : 'denied',
      source: 'grant',
      reason: label,
    );
  }

  void revoke(String id) {
    grants.removeWhere((g) => g.id == id);
    audit.insert(0, 'revoked $id');
    if (audit.length > 200) audit.removeLast();
    record(tool: '', scope: id, action: 'revoked', source: 'user');
  }

  void revokeAll() {
    grants.clear();
    audit.insert(0, 'revoked all grants');
    record(tool: '', scope: 'all', action: 'revoked', source: 'user');
  }

  String describe() {
    if (grants.isEmpty) return 'No stored permission grants.';
    final buffer = StringBuffer();
    for (final grant in grants.reversed.take(40)) {
      buffer.writeln(
        '- ${grant.decision}  ${grant.scope}  (${grant.label})'
        '${grant.active ? '' : ' [expired]'}',
      );
    }
    return buffer.toString().trimRight();
  }

  String encodeJson() => jsonEncode(toJson());
}
