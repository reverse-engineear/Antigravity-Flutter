import 'dart:convert';

import '../models/automation.dart';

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
      final command = (args['CommandLine'] ?? args['command'])?.toString().trim() ??
          '';
      final head = command.isEmpty ? '' : command.split(RegExp(r'\s+')).first;
      return head.isEmpty ? 'command' : 'command:$head';
    case 'spawn_subagent':
    case 'invoke_subagent':
      return 'agents';
    case 'search_web':
    case 'read_url_content':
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
  final List<PermissionGrant> grants = [];
  final List<String> audit = [];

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
    final trail = json?['audit'];
    if (trail is List) {
      audit
        ..clear()
        ..addAll(trail.map((e) => e.toString()));
    }
  }

  Map<String, dynamic> toJson() => {
        'grants': grants.map((g) => g.toJson()).toList(),
        'audit': audit.take(200).toList(),
      };

  PermissionGrant? lookup(String scope) {
    for (final grant in grants.reversed) {
      if (grant.active && grant.matches(scope)) return grant;
    }
    return null;
  }

  /// A stored decision wins; otherwise the caller decides whether to prompt.
  PermissionDecision? preauthorized(String scope) {
    final grant = lookup(scope);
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
  }) {
    grants.add(
      PermissionGrant(
        id: '${DateTime.now().microsecondsSinceEpoch}-${grants.length}',
        scope: scope,
        label: label,
        decision: allowed ? 'allow' : 'deny',
        persistent: persistent,
        createdAt: DateTime.now().toUtc(),
      ),
    );
    if (grants.length > 200) grants.removeAt(0);
    audit.insert(0, '${allowed ? 'allow' : 'deny'} $scope · $label');
    if (audit.length > 200) audit.removeLast();
  }

  void revoke(String id) {
    grants.removeWhere((g) => g.id == id);
    audit.insert(0, 'revoked $id');
    if (audit.length > 200) audit.removeLast();
  }

  void revokeAll() {
    grants.clear();
    audit.insert(0, 'revoked all grants');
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
