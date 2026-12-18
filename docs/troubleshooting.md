# Troubleshooting

| Symptom | Likely cause | What to do |
| --- | --- | --- |
| App exits before a window with `Failed to initialize GTK` / no display | Started without a display server (SSH/container/CI) | Run under a desktop session, or `xvfb-run -a ~/.local/opt/antigravity/bin/antigravity --help` for smoke checks. |
| Provider call fails with 401/403 | Missing or wrong API key; token lacks access to that model | Settings → Models → Set API key; check plan/quota with the provider. Model ids can be region- or account-gated. |
| Provider 404 "model … is no longer available" | Configured model id retired for new accounts | Update the custom model id (e.g. Gemini `2.5-*` → `gemini-3.1-pro-preview` / `gemini-3.8-flash`), or pick another model. |
| Provider 429 / 503 / "No available workers" | Provider rate limit or upstream worker outage | The gateway retries with backoff; switch model/fallback chain or wait. Check the status with `dart run tool/pack_probe.dart` or the provider dashboard. |
| Agent waits forever on a tool | Approval bar is hidden behind a dialog/panel | Answer the approval bar above the composer (Approve/Deny); settings → Application → *Resume interrupted runs* controls crash recovery. |
| Browser panel says no Chromium or closes with SIGTRAP | Chrome/Chromium missing or sandbox denied in this container | Install Chrome/Chromium or set Settings → Browser → Chromium executable. On root/containers the app passes `--no-sandbox`; run `dart run tool/browser_probe.dart --executable /path/to/chrome` for a diagnostic. PRoot containers may not support Chromium at all (known limitation). |
| Browser download never appears in the workspace | Download approval pending or denied | Check the approval bar; denied downloads are cancelled and listed as `denied` in the Browser downloads pane. Approved files land in `.antigravity/downloads/`. |
| Browser opens pages you did not intend | Domain policy empty | Settings → Browser → Browser actuation rules: add allowed/blocked patterns; blocked wins. |
| Sandbox not enforced (rlimit fallback shown) | `bwrap` unavailable or mounts denied (e.g. PRoot) | Install bubblewrap and run on a normal kernel; until then commands run with rlimit limits and the app says so in Settings → Application → Command sandbox. |
| Command refused: "needs explicit approval" | Destructive command with approval required, and no confirmer in the runner | Approve the prompt in the UI; subagents/pipelines intentionally refuse commands that need dangerous approval rather than inheriting a blanket allow. |
| Tool file access: "Path escapes the workspace" | Path resolves outside the opened folder via `..`/symlink | Keep paths inside the workspace; use an absolute path only after adding that root as the workspace. |
| MCP server stays "connecting"/"error" | Wrong command/args/env, missing binary, bad URL/auth | Settings → Plugins: check the row tooltip/log tail; use the health-check button; for HTTP verify headers/OAuth sign-in. `allowedTools` hides tools if names do not match exactly. |
| MCP tool call failed but server shows ready | Server restarted or transport dropped | The call is not replayed; the manager reconnects for the next call. Check health, then ask the agent to retry. |
| "Credential storage: unavailable / not encrypted" | No keyring (`secret-tool`/DBus) on the host | The app falls back to an encrypted local file if `openssl` exists, else plain 0600 file. Install `libsecret-tools` and run under a desktop session for keyring storage. |
| Audit export missing/failed | App data directory not writable | Check permissions on `~/.local/share/com.example.antigravity_flutter/antigravity_flutter`; Export CSV/JSON writes `audit.csv`/`audit.json` there. |
| Update failed: "Checksum mismatch" | Tarball was truncated/tampered or manifest is stale | Re-check the manifest URL/channel; the app deletes failed downloads and installs nothing. |
| Update failed: "Signature rejected" / "no public key is configured" | Manifest signature does not match the artifact, or Settings has no update public key | Configure the matching public key in Settings → Application → Updates; never install an unsigned artifact you did not build. |
| Update failed: "not an installed bundle" | Running from `build/linux/.../bundle` (development build) | Install with the tarball's `install.sh` first; the app won't guess a prefix for a dev build. |
| New version fails to start after update | Bad release | The launcher rolls back once automatically after ~20 s; or run `~/.local/opt/antigravity/bin/antigravity --rollback`. |
| `git` operations fail in a project | Not a git repo or missing git identity | Run `git init` and set `user.name`/`user.email`; the app shows actionable errors for missing git. |
| Subagent worktree merge says workspace has uncommitted changes | Main workspace dirty | Commit/stash main changes, then Merge again from the Agent manager; or Discard the worktree. |
| Merge conflict in worktree | Child and main changed the same lines | Resolve files in the workspace editor; *Continue merge* refuses files that still contain `<<<<<<<`/`>>>>>>>` markers; *Abort merge* restores the workspace. |
| App forgets the active rule pack | Workspace changed or pack cleared | Packs are workspace-relative; switching workspaces resets the choice. Select the model again or click the chip in the Rules panel. |
| Golden tests fail after UI edits | Expected layout changed | `flutter test --update-goldens test/golden_hub_test.dart` and review the image diff. |
| `tool/check_licenses.py` fails | New dependency with disallowed/unknown license, or stale notices | Run `python3 tool/third_party_notices.py`, review the license, replace the dependency if it is GPL/unknown. |
| `tool/run` scripts can't find `dart` warning as root | Flutter tool prints a root warning; harmless in containers | Use a non-root user for desktop use; warning is informational. |

For data locations, what is stored and what is sent, see `docs/privacy.md`. For
build/verification gaps see `RELEASE_READINESS.md`.
