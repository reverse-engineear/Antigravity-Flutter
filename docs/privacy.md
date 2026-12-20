# Privacy

This app is local-first. It has no analytics, no telemetry, no crash upload and
no account system. A crash is recorded locally with the home path and
credential-shaped values scrubbed; after a restart you see the report and
choose to discard it, copy it, or include it in a diagnostics bundle. Nothing
leaves the machine unless you configure a provider or explicitly ask for it.

## What is stored on disk

The app writes under the platform support directory. On Linux that is
`~/.local/share/com.example.antigravity_flutter/antigravity_flutter`
(`XDG_DATA_HOME` is honoured). The first launch after onboarding records a
diagnostics/telemetry preference; this build collects none either way, and the
full policy is available in the app from Settings > Application > Privacy
policy.

| File / directory                                                                | Contents                                                                                                                                                     |
|---------------------------------------------------------------------------------|--------------------------------------------------------------------------------------------------------------------------------------------------------------|
| `settings.json`                                                                 | Workspace path, model choice, feature flags, non-secret preferences                                                                                          |
| `conversations.json`                                                            | Chat transcripts, tool calls and their output, task lists                                                                                                    |
| `runs.json`                                                                     | Crash-recovery journal: current run, last user text, tool names and summaries                                                                                |
| `crash.json`                                                                    | Up to five unexpected-close reports: time, app version, platform, scrubbed message and stack. Only written when the app crashes; removed when you discard it |
| `secrets.dpapi.json`                                                            | Credentials encrypted per Windows user with DPAPI (`ProtectedData`, CurrentUser) on Windows                                                                  |
| `secrets.json`, `secrets.key`                                                   | Credentials, only when no OS keyring/DPAPI is available (AES-256-CBC, key 0600)                                                                              |
| `mcp_oauth.json`                                                                | OAuth tokens for remote MCP servers you signed in to                                                                                                         |
| `editor-recovery.json`                                                          | Unsaved editor buffers from the last session, cleared on save/discard                                                                                        |
| `.antigravity/tool-output/*.log`                                                | Full output of a tool call that exceeded the transcript budget                                                                                               |
| `.antigravity/checkpoints/`                                                     | File snapshots for restore                                                                                                                                   |
| `permissions.json`, `usage.json`, `schedules.json`, `memory.json`, `inbox.json` | Grants and audit, token counts, scheduled prompts, remembered facts, notifications                                                                           |
| `.antigravity/downloads/` (workspace)                                           | Browser downloads you approved; pending files stage in a temp directory and are never moved here without approval                                            |
| `.antigravity/browser-profile/` (workspace)                                     | Chromium profile, only when Persistent profile is opted in (cookies/logins persist across launches)                                                          |

With an OS keyring (Linux libsecret / macOS Keychain) or Windows DPAPI,
credentials live there instead and `settings.json` is written without them.
The app never stores credentials in the workspace.

## What is sent over the network

Only what a feature needs:

- **Model providers.** Prompts, conversation history, tool definitions and any
  file or command output the agent includes are sent to the provider you chose.
  That provider's own privacy terms apply. API keys are sent only to that
  provider's endpoint. Before a file read is sent, `read_file` masks
  credential-shaped values (provider keys, AWS/GitHub/Slack tokens, private-key
  blocks, password assignments) and says which lines were masked, even when the
  file name looks harmless. Files with sensitive names such as `.env` or
  `id_rsa` are masked as before. The setting *Scan files for secrets* controls
  the content scan; masking never alters the file on disk.
- **Web fetch and browser.** The URLs the agent opens, plus normal browser
  requests. Pages can see your IP address. If you configure a browser proxy or
  HTTP basic authentication, the proxy/basic-auth credentials are stored in the
  credential vault and sent only to the configured proxy or matching host
  patterns; client-certificate selection uses the certificate already in the
  operating system/browser store via Chromium's AutoSelectCertificateForUrls
  policy.
- **Update check.** A request to the configured manifest URL returns the latest
  version and a download URL. It carries no usage data.
- **MCP servers.** Local servers run as child processes on this machine. Remote
  (SSE/HTTP) servers receive the tool calls you approve.
- **Image generation.** The prompt and requested size go to the configured
  image provider.
- **Semantic search index (off by default).** Only if you explicitly enable
  *Semantic search index* in Settings → Models and run a semantic search, the
  workspace text chunks and your query are sent to the OpenAI-compatible
  `/embeddings` endpoint configured there, and vectors are stored locally in
  `.antigravity/embeddings.json` in that workspace. With the toggle off, no
  embedding request is made and no index file is written.

There is no background upload of transcripts, journals or usage.

## Diagnostics

`Settings → Security → Support bundle` creates a zip **on request**. It contains
the app version, OS, settings, run journal, usage counters, permissions and the
ten newest tool-output logs. It excludes conversations, the credential vault,
OAuth tokens and editor buffers. Every included file is passed through the
redactor, the home path is rewritten to `~`, and the file stays where you saved
it. The app does not upload it; you choose whether to attach it to an issue.

## Retention and deletion

- Clear history and journals in Settings → General/Security.
- Deleting a conversation removes it from `conversations.json`; checkpoints and
  artifacts can be removed separately in the Artifacts panel.
- `uninstall.sh` removes program files and keeps user data by default;
  `uninstall.sh --purge` removes the support and cache directories.
- `editor-recovery.json` is cleared when a buffer is saved or discarded.

## Children

The app is a developer tool and is not directed at children.

## Changes

This document describes the shipped behaviour. If a release adds telemetry or a
hosted service, it must update this file and ask for consent first.
