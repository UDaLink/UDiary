# Security Policy

## Supported versions

| Version | Supported |
| --- | --- |
| 0.1.x (iOS and macOS, pre-release) | Yes, best effort |
| Older | No |

## Reporting a vulnerability

Please **do not** open a public issue. Use GitHub's private vulnerability
reporting on `UDaLink/UDiary` (Security → Report a vulnerability), or email
the maintainer listed on the GitHub profile.

Include:

- affected version and platform;
- a minimal reproduction, ideally a failing test or a crafted file;
- impact: what an attacker gains, and what preconditions they need;
- whether the issue is already public.

You can expect an acknowledgement within 72 hours and a decision within
7 days. Fixes for confirmed issues ship in the next patch release, with credit
unless you prefer to stay anonymous. There is no bug bounty.

## Scope

In scope:

- envelope, KDF, or Keychain handling in `UDiaryCore`;
- sync merge, conflict, or deletion logic that loses or leaks data;
- backup import parsing (ZIP, manifest, payload);
- path handling in the WebDAV client.

Out of scope:

- attacks requiring a jailbroken device or a compromised OS;
- lost passphrases (by design, unrecoverable);
- metadata visible to the WebDAV provider (counts, sizes, timestamps) —
  documented in `docs/threat-model.md`;
- denial of service against your own WebDAV account.

## Safe harbor

Good-faith research on your own data and accounts is welcome. Do not access
other users' storage, and do not run automated scans against public
infrastructure.
