# Export-control review

This note inventories the cryptography and dual-use capabilities in the
repository and records the engineering assessment. It is **not a legal
determination**; the distributor is responsible for confirming obligations in
their jurisdiction (for example U.S. EAR classification, EU dual-use rules or
local encryption import rules) before exporting binaries.

## Cryptography inventory

| Component | Where | What it is |
| --- | --- | --- |
| Hashing / HMAC / SHA-256 | `crypto` package (Dart), `package:http`, TLS stack | Standard, publicly documented algorithms; used for checksums, update manifest verification, token comparison. No custom cipher. |
| Update signature verification | `lib/core/services/update_signer.dart` / update service | Verifies Ed25519/RSA-style signatures produced by the release key (`UPDATE_SIGNING_KEY`), using platform/Dart crypto. Signing private key is not shipped. |
| Secret vault fallback | `lib/core/services/secrets.dart` | AES-256-CBC with PBKDF2 via the system `openssl` CLI; key file is randomly generated on the machine. Preferred path is the OS keyring (`libsecret`, macOS Keychain). |
| Random numbers | Dart `Random.secure()` for IDs and the vault key | OS CSPRNG via the Dart runtime. |
| TLS | Dart `HttpClient`/WebSocket to provider and OAuth endpoints | Standard OS/root certificate validation; no pinning or custom TLS stack. |
| OAuth PKCE | `mcp_oauth.dart` | Standard PKCE flow for remote MCP servers; no embedded client secrets. |

No embedded private keys, no proprietary encryption, no key escrow, no
key-generation services and no export-controlled hardware interfaces are
present. The software is open source under the MIT license; publicly available
open-source encryption source code is treated differently from compiled
commercial crypto in many regimes, and some regimes have notification
exemptions for publicly available source.

## Dual-use agent capabilities

The product is a general-purpose developer agent that can read/write files,
run commands in a sandbox, drive a browser, call MCP tools and download/install
updates only after user approval. It includes:

- a security-hardened tool layer (approvals, plan mode, workspace path
  confinement, egress allowlist, redaction, audit trail);
- optional rule packs under `assets/rules/` that can change model behaviour;
- no built-in exploit generation, credential-stealing service, C2 service or
  malware payloads.

Like any shell/coding assistant, outputs depend on the user's prompts and the
configured model provider. Distribution should carry the terms in
`docs/terms.md`, which state the user's responsibility for lawful use.

## Release checklist

1. Ship the `LICENSE`, `THIRD_PARTY_NOTICES.md`, `docs/privacy.md`,
   `docs/terms.md` and this note with the distribution.
2. Keep the update signing private key off build hosts (CI secret/HSM); ship
   only the public key.
3. If distributing compiled binaries into a jurisdiction that regulates
   encryption, confirm classification and any notification requirement with
   counsel; this repository makes no claim that a classification or exemption
   has been filed.
4. Review new dependencies or bundled native libraries for crypto/export
   classification before a release (the dependency licence audit in
   `docs/supply-chain.md` does not replace this review).
