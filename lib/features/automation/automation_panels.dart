import 'dart:async';
import 'package:flutter/material.dart';

import '../../core/models/automation.dart';
import '../../core/services/agent_defs.dart';
import '../../core/services/audit_export.dart';
import '../../core/services/battle.dart';
import '../../core/services/cost.dart';
import '../../core/services/jobs.dart';
import '../../core/services/llm.dart';
import '../../core/services/memory.dart';
import '../../core/services/mcp_oauth.dart';
import '../../core/state/app_state.dart';
import '../../core/state/automation_hub.dart';
import '../../core/theme.dart';
import '../../core/ui/common.dart';

/// Compact right-panel summary of everything the agent left behind.
class AutomationSection extends StatelessWidget {
  final AppState state;

  const AutomationSection({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final unread = state.hub.inbox.unread;
    final schedules = state.hub.schedules.items.length;
    final grants = state.hub.permissions.grants.length;
    final memories = state.hub.memory.entries.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const SectionLabel('Automation'),
            const Spacer(),
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: TextButton(
                onPressed: () => showAutomationCenter(context, state),
                style: TextButton.styleFrom(
                  foregroundColor: AgColors.accent,
                  visualDensity: VisualDensity.compact,
                  textStyle: const TextStyle(fontSize: 11.5),
                ),
                child: const Text('Open'),
              ),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              StatusPill(
                '$unread inbox',
                unread > 0 ? AgColors.amber : AgColors.textFaint,
              ),
              StatusPill(
                '$schedules scheduled',
                schedules > 0 ? AgColors.violet : AgColors.textFaint,
              ),
              StatusPill(
                '$grants grants',
                grants > 0 ? AgColors.green : AgColors.textFaint,
              ),
              StatusPill('$memories memories', AgColors.textDim),
            ],
          ),
        ),
        if (state.hub.inbox.items.isNotEmpty) ...[
          const SizedBox(height: 8),
          for (final item in state.hub.inbox.items.take(3))
            _InboxRow(state: state, item: item),
        ],
      ],
    );
  }
}

class _InboxRow extends StatelessWidget {
  final AppState state;
  final InboxItem item;

  const _InboxRow({required this.state, required this.item});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () {
        state.hub.inbox.markRead(item.id);
        state.automationChanged();
        showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
            backgroundColor: AgColors.surface,
            title: Text(item.title),
            content: SelectableText(
              item.body.isEmpty ? '(no details)' : item.body,
              style: const TextStyle(fontSize: 12.5, height: 1.5),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Close'),
              ),
            ],
          ),
        );
      },
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 5, 14, 5),
        child: Row(
          children: [
            Icon(
              item.read
                  ? Icons.mark_email_read_outlined
                  : Icons.mark_email_unread,
              size: 13,
              color: item.read ? AgColors.textFaint : AgColors.amber,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                item.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  color: item.read ? AgColors.textFaint : AgColors.textDim,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Full automation center: inbox, schedules, permissions, memory, skills and
/// custom agent definitions in one place, matching the shipped "manage_*" tools.
Future<void> showAutomationCenter(BuildContext context, AppState state) {
  return showDialog<void>(
    context: context,
    builder: (context) => _AutomationCenter(state: state),
  );
}

class _AutomationCenter extends StatefulWidget {
  final AppState state;
  const _AutomationCenter({required this.state});

  @override
  State<_AutomationCenter> createState() => _AutomationCenterState();
}

class _AutomationCenterState extends State<_AutomationCenter>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 9, vsync: this);

  AppState get state => widget.state;

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: AgColors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: SizedBox(
        width: 720,
        height: 560,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 10, 0),
              child: Row(
                children: [
                  const Text(
                    'Automation',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                  ),
                  const Spacer(),
                  IconSquareButton(
                    icon: Icons.close,
                    tooltip: 'Close',
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            TabBar(
              controller: _tabs,
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              labelColor: AgColors.text,
              unselectedLabelColor: AgColors.textFaint,
              indicatorColor: AgColors.accent,
              tabs: [
                Tab(text: 'Inbox (${state.hub.inbox.unread})'),
                Tab(text: 'Schedules (${state.hub.schedules.items.length})'),
                Tab(
                  text: 'Permissions (${state.hub.permissions.grants.length})',
                ),
                Tab(text: 'Memory (${state.hub.memory.entries.length})'),
                Tab(text: 'Skills (${state.hub.skills.skills.length})'),
                Tab(text: 'Agents (${state.hub.agents.definitions.length})'),
                const Tab(text: 'Usage'),
                Tab(text: 'MCP tokens (${state.mcpTokens.length})'),
                Tab(
                  text:
                      'Jobs (${state.jobs.where((job) => job.active).length})',
                ),
              ],
            ),
            Divider(height: 1, color: AgColors.border),
            Expanded(
              child: TabBarView(
                controller: _tabs,
                children: [
                  _InboxTab(state: state, refresh: _refresh),
                  _SchedulesTab(state: state, refresh: _refresh),
                  _PermissionsTab(state: state, refresh: _refresh),
                  _MemoryTab(state: state, refresh: _refresh),
                  _SkillsTab(state: state, refresh: _refresh),
                  _AgentsTab(state: state, refresh: _refresh),
                  _UsageTab(state: state, refresh: _refresh),
                  _TokensTab(state: state, refresh: _refresh),
                  _JobsTab(state: state, refresh: _refresh),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _refresh() {
    state.automationChanged();
    setState(() {});
  }
}

class _InboxTab extends StatelessWidget {
  final AppState state;
  final VoidCallback refresh;
  const _InboxTab({required this.state, required this.refresh});

  @override
  Widget build(BuildContext context) {
    final items = state.hub.inbox.items;
    if (items.isEmpty) {
      return const _Empty('Nothing in the inbox yet.');
    }
    return ListView.separated(
      padding: const EdgeInsets.all(12),
      itemCount: items.length,
      separatorBuilder: (_, __) => Divider(height: 1, color: AgColors.border),
      itemBuilder: (context, index) {
        final item = items[index];
        return ListTile(
          dense: true,
          leading: Icon(
            item.read ? Icons.drafts_outlined : Icons.mark_email_unread,
            size: 16,
            color: item.read ? AgColors.textFaint : AgColors.amber,
          ),
          title: Text(
            item.title,
            style: TextStyle(
              fontSize: 12.5,
              color: item.read ? AgColors.textDim : AgColors.text,
            ),
          ),
          subtitle: Text(
            '${item.kind} · ${item.body.split('\n').first}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11.5, color: AgColors.textFaint),
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!item.read)
                IconButton(
                  tooltip: 'Mark read',
                  iconSize: 16,
                  onPressed: () {
                    state.hub.inbox.markRead(item.id);
                    refresh();
                  },
                  icon: Icon(Icons.done, color: AgColors.green),
                ),
              IconButton(
                tooltip: 'Delete',
                iconSize: 16,
                onPressed: () {
                  state.hub.inbox.remove(item.id);
                  refresh();
                },
                icon: const Icon(Icons.delete_outline),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _SchedulesTab extends StatelessWidget {
  final AppState state;
  final VoidCallback refresh;
  const _SchedulesTab({required this.state, required this.refresh});

  @override
  Widget build(BuildContext context) {
    final items = state.hub.schedules.items;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Scheduled prompts run in a new conversation when the agent is '
                  'idle, or land in the inbox when it is busy.',
                  style: TextStyle(fontSize: 11.5, color: AgColors.textFaint),
                ),
              ),
              FilledButton.icon(
                onPressed: () => _createSchedule(context),
                style: FilledButton.styleFrom(
                  backgroundColor: AgColors.accent,
                  visualDensity: VisualDensity.compact,
                ),
                icon: const Icon(Icons.add, size: 15),
                label: const Text('New', style: TextStyle(fontSize: 12)),
              ),
            ],
          ),
        ),
        Expanded(
          child: items.isEmpty
              ? const _Empty('No scheduled prompts.')
              : ListView.separated(
                  padding: const EdgeInsets.all(12),
                  itemCount: items.length,
                  separatorBuilder: (_, __) =>
                      Divider(height: 1, color: AgColors.border),
                  itemBuilder: (context, index) {
                    final item = items[index];
                    return ListTile(
                      dense: true,
                      leading: Icon(
                        item.recurring ? Icons.repeat : Icons.schedule,
                        size: 16,
                        color: item.enabled
                            ? AgColors.violet
                            : AgColors.textFaint,
                      ),
                      title: Text(
                        item.title.isEmpty ? item.prompt : item.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12.5),
                      ),
                      subtitle: Text(
                        '${item.whenLabel} · ${item.recurrence} · '
                        '${item.enabled ? 'on' : 'paused'}'
                        '${item.runs > 0 ? ' · ran ${item.runs}x' : ''}',
                        style: TextStyle(
                          fontSize: 11,
                          color: AgColors.textFaint,
                        ),
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: item.enabled ? 'Pause' : 'Resume',
                            iconSize: 16,
                            onPressed: () {
                              state.hub.schedules.setEnabled(
                                item.id,
                                !item.enabled,
                              );
                              refresh();
                            },
                            icon: Icon(
                              item.enabled
                                  ? Icons.pause_circle_outline
                                  : Icons.play_circle_outline,
                            ),
                          ),
                          IconButton(
                            tooltip: 'Cancel',
                            iconSize: 16,
                            onPressed: () {
                              state.hub.schedules.remove(item.id);
                              refresh();
                            },
                            icon: const Icon(Icons.delete_outline),
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Future<void> _createSchedule(BuildContext context) async {
    final prompt = TextEditingController();
    final when = TextEditingController(text: '1h');
    var recurrence = 'once';
    final created = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setLocal) => AlertDialog(
          backgroundColor: AgColors.surface,
          title: const Text('Schedule a prompt'),
          content: SizedBox(
            width: 460,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: prompt,
                  maxLines: 4,
                  decoration: const InputDecoration(
                    labelText: 'Prompt',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: when,
                  decoration: const InputDecoration(
                    labelText: 'When (ISO time, 10m, 2h, 3d)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: recurrence,
                  decoration: const InputDecoration(
                    labelText: 'Repeat',
                    border: OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(value: 'once', child: Text('Once')),
                    DropdownMenuItem(value: 'hourly', child: Text('Hourly')),
                    DropdownMenuItem(value: 'daily', child: Text('Daily')),
                    DropdownMenuItem(value: 'weekly', child: Text('Weekly')),
                  ],
                  onChanged: (value) =>
                      setLocal(() => recurrence = value ?? 'once'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              style: FilledButton.styleFrom(backgroundColor: AgColors.accent),
              child: const Text('Schedule'),
            ),
          ],
        ),
      ),
    );
    if (created != true) return;
    final parsed = parseWhenFromText(when.text);
    if (parsed == null || prompt.text.trim().isEmpty) return;
    state.hub.schedules.add(
      prompt: prompt.text.trim(),
      when: parsed,
      recurrence: recurrence,
      conversationId: state.current?.id ?? '',
    );
    refresh();
  }
}

/// Thin wrapper so the panel and the hub share one parser without importing
/// service internals into every widget.
DateTime? parseWhenFromText(String text) {
  final value = text.trim();
  if (value.isEmpty) return null;
  final iso = DateTime.tryParse(value);
  if (iso != null) return iso.toUtc();
  final match = RegExp(
    r'^(\d+)\s*(s|m|h|d|w)$',
  ).firstMatch(value.toLowerCase());
  if (match == null) return null;
  final amount = int.parse(match.group(1)!);
  final unit = match.group(2)!;
  final duration = switch (unit) {
    's' => Duration(seconds: amount),
    'm' => Duration(minutes: amount),
    'h' => Duration(hours: amount),
    'd' => Duration(days: amount),
    _ => Duration(days: amount * 7),
  };
  return DateTime.now().add(duration).toUtc();
}

class _JobsTab extends StatelessWidget {
  final AppState state;
  final VoidCallback refresh;
  const _JobsTab({required this.state, required this.refresh});

  @override
  Widget build(BuildContext context) {
    final jobs = state.jobs;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Agent runs keep going when you switch conversations or '
                  'panels; interrupted runs can be resumed from the recovery '
                  'bar. Completed runs leave one inbox note.',
                  style: TextStyle(fontSize: 11.5, color: AgColors.textFaint),
                ),
              ),
              TextButton(
                onPressed: () {
                  state.jobs.removeWhere((job) => !job.active);
                  state.automationChanged();
                  refresh();
                },
                style: TextButton.styleFrom(
                  foregroundColor: AgColors.red,
                  visualDensity: VisualDensity.compact,
                ),
                child: const Text(
                  'Clear finished',
                  style: TextStyle(fontSize: 12),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: jobs.isEmpty
              ? const _Empty('No agent runs yet.')
              : ListView.separated(
                  padding: const EdgeInsets.all(12),
                  itemCount: jobs.length,
                  separatorBuilder: (_, __) =>
                      Divider(height: 1, color: AgColors.border),
                  itemBuilder: (context, index) {
                    final job = jobs[index];
                    final active = job.active;
                    final color = active
                        ? AgColors.accent
                        : job.status == 'completed'
                        ? AgColors.green
                        : job.status == 'interrupted'
                        ? AgColors.amber
                        : AgColors.red;
                    return ListTile(
                      dense: true,
                      leading: Icon(
                        active ? Icons.autorenew : Icons.task_alt_outlined,
                        size: 16,
                        color: color,
                      ),
                      title: Text(
                        job.title.isEmpty ? 'Untitled run' : job.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12.5),
                      ),
                      subtitle: Text(
                        '${job.status} · ${job.steps} steps'
                        '${job.lastTool.isEmpty ? '' : ' · ${job.lastTool}'}'
                        ' · ${job.duration.inSeconds}s',
                        style: TextStyle(
                          fontSize: 11,
                          color: AgColors.textFaint,
                        ),
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (active && state.streaming)
                            TextButton(
                              onPressed: () {
                                state.stop();
                                refresh();
                              },
                              style: TextButton.styleFrom(
                                foregroundColor: AgColors.red,
                                visualDensity: VisualDensity.compact,
                              ),
                              child: const Text(
                                'Stop',
                                style: TextStyle(fontSize: 11.5),
                              ),
                            ),
                          TextButton(
                            onPressed: () {
                              state.selectConversation(job.conversationId);
                              Navigator.of(context).pop();
                            },
                            style: TextButton.styleFrom(
                              foregroundColor: AgColors.accent,
                              visualDensity: VisualDensity.compact,
                            ),
                            child: const Text(
                              'Open',
                              style: TextStyle(fontSize: 11.5),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _PermissionsTab extends StatelessWidget {
  final AppState state;
  final VoidCallback refresh;
  const _PermissionsTab({required this.state, required this.refresh});

  Future<void> _export(BuildContext context, String format) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      final file = await writeAuditExport(
        store: state.hub.permissions,
        storage: state.settingsStore.storage,
        format: format,
      );
      messenger?.showSnackBar(
        SnackBar(content: Text('Exported audit log to ${file.path}')),
      );
    } catch (error) {
      messenger?.showSnackBar(SnackBar(content: Text('Export failed: $error')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final grants = state.hub.permissions.grants;
    final trail = state.hub.permissions.trail;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Grants skip repeated prompts. Denials block the scope until '
                  'they are revoked.',
                  style: TextStyle(fontSize: 11.5, color: AgColors.textFaint),
                ),
              ),
              TextButton(
                onPressed: grants.isEmpty
                    ? null
                    : () {
                        state.hub.permissions.revokeAll();
                        refresh();
                      },
                style: TextButton.styleFrom(foregroundColor: AgColors.red),
                child: const Text('Revoke all', style: TextStyle(fontSize: 12)),
              ),
            ],
          ),
        ),
        Expanded(
          flex: 2,
          child: grants.isEmpty
              ? const _Empty('No stored grants. The agent will ask normally.')
              : ListView.separated(
                  padding: const EdgeInsets.all(12),
                  itemCount: grants.length,
                  separatorBuilder: (_, __) =>
                      Divider(height: 1, color: AgColors.border),
                  itemBuilder: (context, index) {
                    final grant = grants.reversed.elementAt(index);
                    return ListTile(
                      dense: true,
                      leading: Icon(
                        grant.decision == 'allow'
                            ? Icons.verified_user_outlined
                            : Icons.block,
                        size: 16,
                        color: grant.decision == 'allow'
                            ? AgColors.green
                            : AgColors.red,
                      ),
                      title: Text(
                        grant.scope,
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 12,
                        ),
                      ),
                      subtitle: Text(
                        '${grant.label} · ${grant.active ? 'active' : 'expired'}',
                        style: TextStyle(
                          fontSize: 11,
                          color: AgColors.textFaint,
                        ),
                      ),
                      trailing: IconButton(
                        tooltip: 'Revoke',
                        iconSize: 16,
                        onPressed: () {
                          state.hub.permissions.revoke(grant.id);
                          refresh();
                        },
                        icon: const Icon(Icons.delete_outline),
                      ),
                    );
                  },
                ),
        ),
        Divider(height: 1, color: AgColors.border),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 8, 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Audit trail (${trail.length}) · secrets and home paths are '
                  'scrubbed',
                  style: TextStyle(fontSize: 11.5, color: AgColors.textFaint),
                ),
              ),
              TextButton(
                onPressed: trail.isEmpty ? null : () => _export(context, 'csv'),
                child: const Text('Export CSV', style: TextStyle(fontSize: 12)),
              ),
              TextButton(
                onPressed: trail.isEmpty
                    ? null
                    : () => _export(context, 'json'),
                child: const Text(
                  'Export JSON',
                  style: TextStyle(fontSize: 12),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          flex: 2,
          child: trail.isEmpty
              ? const _Empty('No audit entries yet.')
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                  itemCount: trail.length,
                  separatorBuilder: (_, __) =>
                      Divider(height: 1, color: AgColors.border),
                  itemBuilder: (context, index) {
                    final event = trail[index];
                    final denied = event.action == 'denied';
                    final stamp = event.time
                        .toLocal()
                        .toIso8601String()
                        .replaceFirst('T', ' ')
                        .split('.')
                        .first;
                    return ListTile(
                      dense: true,
                      leading: Icon(
                        denied
                            ? Icons.block
                            : event.action == 'allowed'
                            ? Icons.check_circle_outline
                            : Icons.history,
                        size: 16,
                        color: denied ? AgColors.red : AgColors.green,
                      ),
                      title: Text(
                        event.summary,
                        style: const TextStyle(fontSize: 12),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        stamp,
                        style: TextStyle(
                          fontSize: 10.5,
                          color: AgColors.textFaint,
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _TokensTab extends StatelessWidget {
  final AppState state;
  final VoidCallback refresh;
  const _TokensTab({required this.state, required this.refresh});

  @override
  Widget build(BuildContext context) {
    final tokens = state.mcpTokens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(14, 10, 14, 0),
          child: Text(
            'Access tokens cached for remote MCP servers. Sign-in happens from '
            'the server row in Settings; revoking a token here forces the next '
            'request to authorize again.',
            style: TextStyle(fontSize: 11.5, color: AgColors.textFaint),
          ),
        ),
        Expanded(
          child: tokens.isEmpty
              ? const _Empty('No MCP tokens cached.')
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                  itemCount: tokens.length,
                  separatorBuilder: (_, __) =>
                      Divider(height: 1, color: AgColors.border),
                  itemBuilder: (context, index) {
                    final token = tokens[index];
                    return ListTile(
                      dense: true,
                      leading: Icon(
                        Icons.key_outlined,
                        size: 16,
                        color: AgColors.accent,
                      ),
                      title: Text(
                        token.label,
                        style: const TextStyle(fontSize: 12.5),
                      ),
                      subtitle: Text(
                        _describe(token),
                        style: TextStyle(
                          fontSize: 11,
                          color: AgColors.textFaint,
                        ),
                      ),
                      trailing: TextButton(
                        onPressed: () {
                          state.revokeMcpToken(token.resource);
                          refresh();
                        },
                        style: TextButton.styleFrom(
                          foregroundColor: AgColors.red,
                          visualDensity: VisualDensity.compact,
                        ),
                        child: const Text(
                          'Revoke',
                          style: TextStyle(fontSize: 12),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  String _describe(McpOAuthSession token) {
    final expiry = token.credentials.expiresAt;
    final scope = token.scope.isEmpty ? 'default scope' : token.scope;
    if (expiry == null) return '$scope · no expiry';
    final left = expiry.difference(DateTime.now());
    if (left.isNegative) return '$scope · expired';
    final minutes = left.inMinutes;
    final when = minutes < 60
        ? '$minutes min left'
        : minutes < 24 * 60
        ? '${left.inHours} h left'
        : '${left.inDays} d left';
    return '$scope · $when';
  }
}

class _UsageTab extends StatelessWidget {
  final AppState state;
  final VoidCallback refresh;
  const _UsageTab({required this.state, required this.refresh});

  String _shortModel(String id) => id.contains('/') ? id.split('/').last : id;

  @override
  Widget build(BuildContext context) {
    final hub = state.hub;
    final total = hub.usage;
    final models = hub.usageByModel.entries.toList()
      ..sort((a, b) => b.value.total.compareTo(a.value.total));
    final cost = models.fold<double>(
      0,
      (sum, entry) => sum + entry.value.cost(entry.key),
    );
    final alerts = evaluateBudgetAlerts(
      limits: state.budgetLimits,
      sessionTokens: state.sessionTokens,
      sessionCost: state.sessionCost,
    );
    final today = AutomationHub.usageDayKey(DateTime.now());
    final days = hub.usageByDay.keys.toList()..sort((a, b) => b.compareTo(a));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 10, 0),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Tokens reported by the model provider, priced with the '
                  'built-in catalog. Subagent and battle runs are included.',
                  style: TextStyle(fontSize: 11.5, color: AgColors.textFaint),
                ),
              ),
              TextButton(
                onPressed: () {
                  hub.resetUsage();
                  refresh();
                },
                style: TextButton.styleFrom(
                  foregroundColor: AgColors.red,
                  visualDensity: VisualDensity.compact,
                ),
                child: const Text('Reset', style: TextStyle(fontSize: 12)),
              ),
            ],
          ),
        ),
        if (alerts.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color:
                    (alerts.any((alert) => alert.reached)
                            ? AgColors.red
                            : AgColors.amber)
                        .withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: alerts.any((alert) => alert.reached)
                      ? AgColors.red
                      : AgColors.amber,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final alert in alerts)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Row(
                        children: [
                          Icon(
                            alert.reached
                                ? Icons.error_outline
                                : Icons.warning_amber_rounded,
                            size: 14,
                            color: alert.reached
                                ? AgColors.red
                                : AgColors.amber,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              alert.message,
                              style: const TextStyle(fontSize: 11.5),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AgColors.surfaceHi,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: AgColors.border),
            ),
            child: Row(
              children: [
                _UsageStat('Tokens', total.label),
                _UsageStat('Calls', '${total.calls}'),
                _UsageStat('Cost', '\$${cost.toStringAsFixed(4)}'),
              ],
            ),
          ),
        ),
        Expanded(
          child: days.isEmpty
              ? const _Empty(
                  'No usage recorded yet. Daily per-model totals appear here.',
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                  children: [
                    for (final day in days) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(2, 8, 2, 4),
                        child: Text(
                          day == today ? 'Today · $day' : day,
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.5,
                            color: AgColors.textFaint,
                          ),
                        ),
                      ),
                      for (final entry in hub.usageByDay[day]!.entries)
                        ListTile(
                          dense: true,
                          leading: Icon(
                            Icons.receipt_long_outlined,
                            size: 16,
                            color: AgColors.accent,
                          ),
                          title: Text(
                            _shortModel(entry.key),
                            style: const TextStyle(fontSize: 12.5),
                          ),
                          subtitle: Text(
                            '${entry.value.label} · ${entry.value.calls} calls',
                            style: TextStyle(
                              fontSize: 11,
                              color: AgColors.textFaint,
                            ),
                          ),
                          trailing: Text(
                            entry.value.costLabel(entry.key),
                            style: TextStyle(
                              fontSize: 11.5,
                              fontFamily: 'monospace',
                              color: AgColors.textDim,
                            ),
                          ),
                        ),
                      Divider(height: 1, color: AgColors.border),
                    ],
                  ],
                ),
        ),
      ],
    );
  }
}

class _UsageStat extends StatelessWidget {
  final String label;
  final String value;
  const _UsageStat(this.label, this.value);

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(fontSize: 10.5, color: AgColors.textFaint),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}

class _MemoryTab extends StatelessWidget {
  final AppState state;
  final VoidCallback refresh;
  const _MemoryTab({required this.state, required this.refresh});

  @override
  Widget build(BuildContext context) {
    final entries = state.hub.memory.entries;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Durable facts are injected into the system prompt when they '
                  'match the request.',
                  style: TextStyle(fontSize: 11.5, color: AgColors.textFaint),
                ),
              ),
              FilledButton.icon(
                onPressed: () => _addMemory(context),
                style: FilledButton.styleFrom(
                  backgroundColor: AgColors.accent,
                  visualDensity: VisualDensity.compact,
                ),
                icon: const Icon(Icons.add, size: 15),
                label: const Text('Add', style: TextStyle(fontSize: 12)),
              ),
            ],
          ),
        ),
        Expanded(
          child: entries.isEmpty
              ? const _Empty('No memories stored.')
              : ListView.separated(
                  padding: const EdgeInsets.all(12),
                  itemCount: entries.length,
                  separatorBuilder: (_, __) =>
                      Divider(height: 1, color: AgColors.border),
                  itemBuilder: (context, index) {
                    final entry = entries.reversed.elementAt(index);
                    return ListTile(
                      dense: true,
                      leading: Icon(
                        Icons.psychology_outlined,
                        size: 16,
                        color: AgColors.violet,
                      ),
                      title: Text(
                        entry.text,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12.5),
                      ),
                      subtitle: Text(
                        '${MemoryStore.scopeLabel(entry.scope)} · used '
                        '${entry.uses}x'
                        '${entry.tags.isEmpty ? '' : ' · ${entry.tags.join(', ')}'}',
                        style: TextStyle(
                          fontSize: 11,
                          color: AgColors.textFaint,
                        ),
                      ),
                      onTap: () => _editMemory(context, entry),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: 'Edit',
                            iconSize: 16,
                            onPressed: () => _editMemory(context, entry),
                            icon: const Icon(Icons.edit_outlined),
                          ),
                          IconButton(
                            tooltip: 'Forget',
                            iconSize: 16,
                            onPressed: () {
                              state.hub.memory.remove(entry.id);
                              refresh();
                            },
                            icon: const Icon(Icons.delete_outline),
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Future<void> _addMemory(BuildContext context) async {
    final controller = TextEditingController();
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AgColors.surface,
        title: const Text('Add memory'),
        content: TextField(
          controller: controller,
          maxLines: 4,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: 'For example: the API uses snake_case responses.',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: FilledButton.styleFrom(backgroundColor: AgColors.accent),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (saved != true || controller.text.trim().isEmpty) return;
    state.hub.memory.add(controller.text.trim(), project: state.hub.workspace);
    refresh();
  }

  Future<void> _editMemory(BuildContext context, MemoryEntry entry) async {
    final text = TextEditingController(text: entry.text);
    final tags = TextEditingController(text: entry.tags.join(', '));
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AgColors.surface,
        title: const Text('Edit memory'),
        content: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: text,
                maxLines: 4,
                autofocus: true,
                style: const TextStyle(fontSize: 12.5),
                decoration: const InputDecoration(
                  labelText: 'Fact',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: tags,
                style: const TextStyle(fontSize: 12.5),
                decoration: const InputDecoration(
                  labelText: 'Tags (comma separated)',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: FilledButton.styleFrom(backgroundColor: AgColors.accent),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (saved != true) return;
    final parsed = tags.text
        .split(',')
        .map((tag) => tag.trim())
        .where((tag) => tag.isNotEmpty)
        .toList();
    state.hub.memory.update(entry.id, text: text.text, tags: parsed);
    text.dispose();
    tags.dispose();
    refresh();
  }
}

class _SkillsTab extends StatelessWidget {
  final AppState state;
  final VoidCallback refresh;
  const _SkillsTab({required this.state, required this.refresh});

  @override
  Widget build(BuildContext context) {
    final skills = state.hub.skills.skills;
    if (skills.isEmpty) {
      return const _Empty(
        'No skills found. Add .antigravity/skills/<name>/SKILL.md in the '
        'workspace or your home directory.',
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.all(12),
      itemCount: skills.length,
      separatorBuilder: (_, __) => Divider(height: 1, color: AgColors.border),
      itemBuilder: (context, index) {
        final skill = skills[index];
        final enabled = !state.hub.skills.disabled.contains(skill.id);
        return ListTile(
          dense: true,
          leading: Icon(
            Icons.auto_awesome_motion,
            size: 16,
            color: AgColors.accent,
          ),
          title: Text(skill.name, style: const TextStyle(fontSize: 12.5)),
          subtitle: Text(
            skill.summary,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11, color: AgColors.textFaint),
          ),
          trailing: Switch(
            value: enabled,
            onChanged: (value) {
              if (value) {
                state.hub.skills.disabled.remove(skill.id);
              } else {
                state.hub.skills.disabled.add(skill.id);
              }
              refresh();
            },
          ),
        );
      },
    );
  }
}

class _AgentsTab extends StatelessWidget {
  final AppState state;
  final VoidCallback refresh;
  const _AgentsTab({required this.state, required this.refresh});

  @override
  Widget build(BuildContext context) {
    final agents = state.hub.agents.definitions;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Custom subagents are markdown files with front matter. The '
                  'agent can also create them with define_subagent.',
                  style: TextStyle(fontSize: 11.5, color: AgColors.textFaint),
                ),
              ),
              FilledButton.icon(
                onPressed: () => _createAgent(context),
                style: FilledButton.styleFrom(
                  backgroundColor: AgColors.accent,
                  visualDensity: VisualDensity.compact,
                ),
                icon: const Icon(Icons.add, size: 15),
                label: const Text('New', style: TextStyle(fontSize: 12)),
              ),
            ],
          ),
        ),
        Expanded(
          child: agents.isEmpty
              ? const _Empty('No custom agents defined.')
              : ListView.separated(
                  padding: const EdgeInsets.all(12),
                  itemCount: agents.length,
                  separatorBuilder: (_, __) =>
                      Divider(height: 1, color: AgColors.border),
                  itemBuilder: (context, index) {
                    final agent = agents[index];
                    return ListTile(
                      dense: true,
                      leading: Icon(
                        Icons.smart_toy_outlined,
                        size: 16,
                        color: AgColors.green,
                      ),
                      title: Text(
                        '${agent.name}  (${agent.id})',
                        style: const TextStyle(fontSize: 12.5),
                      ),
                      subtitle: Text(
                        agent.description.isEmpty
                            ? agent.instructions.split('\n').first
                            : agent.description,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          color: AgColors.textFaint,
                        ),
                      ),
                      trailing: IconButton(
                        tooltip: 'Delete',
                        iconSize: 16,
                        onPressed: () {
                          state.hub.agents.remove(agent.id);
                          refresh();
                        },
                        icon: const Icon(Icons.delete_outline),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Future<void> _createAgent(BuildContext context) async {
    final name = TextEditingController();
    final description = TextEditingController();
    final instructions = TextEditingController();
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AgColors.surface,
        title: const Text('New subagent'),
        content: SizedBox(
          width: 480,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: name,
                decoration: const InputDecoration(
                  labelText: 'Name',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: description,
                decoration: const InputDecoration(
                  labelText: 'Description',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: instructions,
                maxLines: 6,
                decoration: const InputDecoration(
                  labelText: 'Instructions',
                  alignLabelWithHint: true,
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: FilledButton.styleFrom(backgroundColor: AgColors.accent),
            child: const Text('Create'),
          ),
        ],
      ),
    );
    if (saved != true) return;
    final id = name.text.trim().isEmpty
        ? 'agent-${DateTime.now().millisecondsSinceEpoch}'
        : name.text.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-');
    state.hub.agents.add(
      AgentDefinition(
        id: id,
        name: name.text.trim().isEmpty ? id : name.text.trim(),
        description: description.text.trim(),
        instructions: instructions.text.trim(),
      ),
    );
    refresh();
  }
}

class _Empty extends StatelessWidget {
  final String message;
  const _Empty(this.message);

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          message,
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12, color: AgColors.textFaint),
        ),
      ),
    );
  }
}

/// Blocks the shell while the agent waits for a durable permission decision.
class PermissionGate extends StatefulWidget {
  final AppState state;
  final Widget child;
  const PermissionGate({super.key, required this.state, required this.child});

  @override
  State<PermissionGate> createState() => _PermissionGateState();
}

class _PermissionGateState extends State<PermissionGate> {
  String? _shownFor;

  @override
  Widget build(BuildContext context) {
    final request = widget.state.pendingPermission;
    if (request != null && _shownFor != request.scope) {
      _shownFor = request.scope;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final current = widget.state.pendingPermission;
        if (current == null) return;
        showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (context) => _PermissionDialog(
            scope: current.scope,
            reason: current.reason,
            persistent: current.persistent,
            onDecision: (allowed, duration) =>
                widget.state.resolvePermissionChoice(allowed, duration),
          ),
        ).whenComplete(() => _shownFor = null);
      });
    }
    return widget.child;
  }
}

class _PermissionDialog extends StatefulWidget {
  final String scope;
  final String reason;
  final bool persistent;
  final void Function(bool allowed, String duration) onDecision;

  const _PermissionDialog({
    required this.scope,
    required this.reason,
    required this.persistent,
    required this.onDecision,
  });

  @override
  State<_PermissionDialog> createState() => _PermissionDialogState();
}

class _PermissionDialogState extends State<_PermissionDialog> {
  late String _duration = widget.persistent ? 'always' : 'session';

  static const _labels = <String, String>{
    'once': 'Once',
    'session': 'This session',
    'project': 'This project',
    'always': 'Always',
  };

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AgColors.surface,
      title: const Text('Permission request'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'The agent asks for a durable grant.',
            style: TextStyle(fontSize: 12.5, color: AgColors.textDim),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: AgColors.canvas,
              borderRadius: BorderRadius.circular(7),
              border: Border.all(color: AgColors.border),
            ),
            child: SelectableText(
              widget.scope,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
            ),
          ),
          if (widget.reason.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              widget.reason,
              style: const TextStyle(fontSize: 12, height: 1.5),
            ),
          ],
          const SizedBox(height: 14),
          Row(
            children: [
              Text(
                'Allow for:',
                style: TextStyle(fontSize: 12, color: AgColors.textDim),
              ),
              const SizedBox(width: 10),
              DropdownButton<String>(
                value: _duration,
                dropdownColor: AgColors.surface,
                style: const TextStyle(fontSize: 12.5),
                items: [
                  for (final entry in _labels.entries)
                    DropdownMenuItem(
                      value: entry.key,
                      child: Text(entry.value),
                    ),
                ],
                onChanged: (value) {
                  if (value != null) setState(() => _duration = value);
                },
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(switch (_duration) {
            'once' => 'Allows this call only; the next call asks again.',
            'session' => 'Remembered until Antigravity quits.',
            'project' => 'Remembered for this workspace folder.',
            _ => 'Remembered for every workspace on this machine.',
          }, style: TextStyle(fontSize: 11, color: AgColors.textFaint)),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () {
            widget.onDecision(false, 'always');
            Navigator.pop(context);
          },
          style: TextButton.styleFrom(foregroundColor: AgColors.textDim),
          child: const Text('Deny'),
        ),
        FilledButton(
          onPressed: () {
            widget.onDecision(true, _duration);
            Navigator.pop(context);
          },
          style: FilledButton.styleFrom(backgroundColor: AgColors.accent),
          child: const Text('Allow'),
        ),
      ],
    );
  }
}

/// Blocks the shell while the agent's `ask_question` call waits for an answer.
class QuestionGate extends StatefulWidget {
  final AppState state;
  final Widget child;
  const QuestionGate({super.key, required this.state, required this.child});

  @override
  State<QuestionGate> createState() => _QuestionGateState();
}

class _QuestionGateState extends State<QuestionGate> {
  PendingQuestion? _shownFor;

  @override
  Widget build(BuildContext context) {
    final request = widget.state.pendingQuestion;
    if (request != null && !identical(_shownFor, request)) {
      _shownFor = request;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final current = widget.state.pendingQuestion;
        if (current == null) return;
        showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (context) => _QuestionDialog(
            request: current,
            onAnswer: widget.state.answerQuestion,
          ),
        ).whenComplete(() => _shownFor = null);
      });
    }
    return widget.child;
  }
}

class _QuestionDialog extends StatefulWidget {
  final PendingQuestion request;
  final void Function(String) onAnswer;

  const _QuestionDialog({required this.request, required this.onAnswer});

  @override
  State<_QuestionDialog> createState() => _QuestionDialogState();
}

class _QuestionDialogState extends State<_QuestionDialog> {
  final TextEditingController _answer = TextEditingController();

  @override
  void dispose() {
    _answer.dispose();
    super.dispose();
  }

  void _submit(String value) {
    widget.onAnswer(value);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AgColors.surface,
      title: const Text('The agent has a question'),
      content: SizedBox(
        width: 480,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SelectableText(
              widget.request.question,
              style: const TextStyle(fontSize: 13, height: 1.5),
            ),
            if (widget.request.options.isNotEmpty) ...[
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final option in widget.request.options)
                    OutlinedButton(
                      onPressed: () => _submit(option),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AgColors.text,
                        side: BorderSide(color: AgColors.borderHi),
                        visualDensity: VisualDensity.compact,
                      ),
                      child: Text(option, style: const TextStyle(fontSize: 12)),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 14),
            TextField(
              controller: _answer,
              autofocus: true,
              maxLines: 3,
              minLines: 1,
              style: const TextStyle(fontSize: 12.5),
              decoration: const InputDecoration(
                labelText: 'Your answer',
                border: OutlineInputBorder(),
              ),
              onSubmitted: _submit,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => _submit(''),
          style: TextButton.styleFrom(foregroundColor: AgColors.textDim),
          child: const Text('Dismiss'),
        ),
        FilledButton(
          onPressed: () => _submit(_answer.text),
          style: FilledButton.styleFrom(backgroundColor: AgColors.accent),
          child: const Text('Send'),
        ),
      ],
    );
  }
}

/// Arena view: 2-4 models answer the same prompt side by side.
Future<void> showBattleDialog(BuildContext context, AppState state) async {
  final prompt = TextEditingController(text: state.lastUserPrompt);
  final chosen = <String>{state.selectedModel.label};
  var run = ValueNotifier<BattleRun?>(null);
  final models = state.models;

  await showDialog<void>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setLocal) => AlertDialog(
        backgroundColor: AgColors.surface,
        title: const Text('Model battle'),
        content: SizedBox(
          width: 860,
          height: 520,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: prompt,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Prompt',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final model in models.take(16))
                    FilterChip(
                      label: Text(
                        model.label,
                        style: const TextStyle(fontSize: 11),
                      ),
                      selected: chosen.contains(model.label),
                      onSelected: (value) => setLocal(() {
                        if (value) {
                          if (chosen.length < 4) chosen.add(model.label);
                        } else {
                          chosen.remove(model.label);
                        }
                      }),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  FilledButton(
                    onPressed: chosen.length < 2
                        ? null
                        : () async {
                            final picked = state.models
                                .where((m) => chosen.contains(m.label))
                                .toList();
                            final service = BattleService(
                              LlmService(state.settings),
                            );
                            final battle = await service.run(
                              prompt: prompt.text.trim(),
                              models: picked,
                              systemPrompt:
                                  'Answer concisely. This is a blind comparison.',
                              onUpdate: (value) => run.value = value,
                            );
                            run.value = battle;
                          },
                    style: FilledButton.styleFrom(
                      backgroundColor: AgColors.accent,
                    ),
                    child: const Text('Run battle'),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    'Pick 2-4 models. The winner can be copied into the chat.',
                    style: TextStyle(fontSize: 11, color: AgColors.textFaint),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Expanded(
                child: ValueListenableBuilder<BattleRun?>(
                  valueListenable: run,
                  builder: (context, battle, _) {
                    if (battle == null) {
                      return const _Empty('No battle yet.');
                    }
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final candidate in battle.candidates)
                          Expanded(
                            child: Container(
                              margin: const EdgeInsets.only(right: 8),
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: AgColors.canvas,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: AgColors.border),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          candidate.model.label,
                                          style: const TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                      Text(
                                        '${candidate.tokenLabel} · '
                                        '${candidate.elapsed.inSeconds}s',
                                        style: TextStyle(
                                          fontSize: 10,
                                          color: AgColors.textFaint,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  Expanded(
                                    child: SingleChildScrollView(
                                      child: SelectableText(
                                        candidate.error ?? candidate.text,
                                        style: const TextStyle(
                                          fontSize: 11.5,
                                          height: 1.5,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    ),
  );
  run.dispose();
}
