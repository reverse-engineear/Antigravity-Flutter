import 'package:flutter/material.dart';

import '../../core/theme.dart';

/// In-app privacy policy page. Mirrors `docs/privacy.md`; the build is
/// local-first and sends nothing unless a feature needs it.
Future<void> showPrivacyPolicyDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (dialog) => AlertDialog(
      backgroundColor: AgColors.surface,
      title: Text(
        'Privacy policy',
        style: TextStyle(fontSize: 15, color: AgColors.text),
      ),
      content: SizedBox(
        width: 620,
        height: 460,
        child: SingleChildScrollView(
          child: SelectableText(
            kPrivacyPolicyText,
            style: TextStyle(fontSize: 12, height: 1.5),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialog).pop(),
          child: Text('Close'),
        ),
      ],
    ),
  );
}

const String kPrivacyPolicyText = '''
Antigravity is local-first.

No analytics, no telemetry, no crash upload and no account system are part of this build. Nothing leaves this machine unless you configure a model provider, open a URL or ask the agent to use the network.

What is stored on disk
- settings.json — workspace path, model choice, feature flags and preferences (not API keys when a keyring is available).
- conversations.json — chat transcripts, tool calls and their output, task lists.
- runs.json — the crash-recovery journal for an interrupted run.
- crash.json — up to five unexpected-close reports, scrubbed of home paths and credential-shaped values. Written only on a crash.
- secrets.json / secrets.key or the OS keyring — provider keys and MCP/git tokens. The encrypted-file fallback uses AES-256-CBC with a local 0600 key file.
- permissions.json, usage.json, schedules.json, memory.json, inbox.json — grants and audit trail, token counters, scheduled prompts, remembered facts, notifications.
- .antigravity/ in a workspace — checkpoints, tool-output logs, approved downloads and (if enabled) the opt-in browser profile.

What is sent over the network
- Model providers: prompts, history, tool definitions and any tool output sent to the provider you chose. That provider's terms apply. API keys go only to that provider's endpoint.
- Web fetch and browser: the URLs the agent opens and normal browser requests.
- Update check: a request to the configured manifest URL; no usage data is attached.
- MCP servers: local servers run as child processes; remote servers receive the tool calls you approve.
- Image generation: the prompt and size go to the configured provider.

Reads of credential-shaped file content are masked before entering the model context; the file on disk is not modified.

Diagnostics
Support bundles are created only when you ask for them. They contain the version, OS, settings, run journal, usage counters, permissions and recent tool-output logs, and exclude conversations, credentials, OAuth tokens and editor buffers.

Your controls
- Choose "No thanks" or "Allow diagnostics" on first run (or in Settings) — this build collects nothing either way; the answer is recorded for future opt-in diagnostics.
- Settings → Security: secret scanning, redaction, egress allowlists and credential storage backend.
- Settings → Application: crash reports and support bundle.
- Delete any file listed above, or remove a workspace's .antigravity folder, to clear that data.
''';
