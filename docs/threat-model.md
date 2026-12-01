# Threat Model

## Assets

1. Diary text, dates, notebook names, tag names.
2. The diary passphrase and the derived AES key.
3. The integrity of the local database and of cloud copies.
4. The fact that a person keeps a diary at all (metadata).

## Adversaries

| Adversary | Capability | Mitigation |
| --- | --- | --- |
| WebDAV provider | Reads every stored byte, logs requests, may retain deleted files | Per-file AES-256-GCM; UUID-only names; no plaintext metadata beyond schema and counts |
| Network attacker | Observes or modifies traffic | TLS to the WebDAV host; GCM authentication rejects modified ciphertext |
| Thief with the locked device | Has the disk image | Database is inside the app sandbox; key in Keychain with `AfterFirstUnlockThisDeviceOnly`; App Lock gates the UI |
| Thief with an unlocked device | Can open the app | App Lock (Face ID / passcode); auto-lock after 1 minute in background |
| Malicious backup file | Crafts a `.udiary` to exploit the importer | Envelope authentication, ZIP bounds checks, single transaction, no code execution |
| Server-side coercion | Demands stored data | Provider only holds ciphertext; passphrase is not escrowed |
| Shoulder surfing | Sees the screen | No sensitive content on the lock screen; app switcher snapshot covered when locked |

## What the server can still infer

- Number of entries and their approximate size (ciphertext length).
- Update times (WebDAV `getlastmodified`).
- One library ID shared across devices.
- That the user uses UDiary, if the folder name is not changed.

The app does not pad ciphertext, so sizes leak rough entry length. This is an
accepted trade-off for v1; padding is a candidate for v2.

## Key handling

- Argon2id with 64 MiB / 3 iterations / 1 lane; 16-byte random salt per
  library. This is above OWASP's 2024 minimum for Argon2id (19 MiB, t=2, p=1)
  and keeps unlock under ~0.5 s on modern phones.
- The passphrase is NFKC-normalized before derivation so all platforms agree.
- The derived key is stored in the Keychain (`AfterFirstUnlockThisDeviceOnly`)
  to allow background sync. It is never written to the database or logs.
- Locking the UI does not wipe the key; locking the vault does.
- A wrong passphrase produces an authentication failure, not a fallback or a
  partial decrypt.

## Residual risks

1. **Weak passphrases.** Argon2 slows guessing but cannot fix "123456". The
   onboarding copy pushes a password manager; a future version can add a
   strength meter and a minimum length beyond 6.
2. **Unlocked device.** App Lock is a UI gate, not a second encryption layer.
   An attacker with a jailbroken device and the app unlocked can read the
   SQLite file.
3. **iOS backups.** The app's container may be included in an encrypted
   iTunes/iCloud device backup. That backup is protected by Apple's keys, not
   by the diary passphrase.
4. **Screenshots and screen recording.** The app cannot prevent the user from
   capturing content; it only avoids showing diaries in the app switcher when
   locked.
5. **Clock skew.** Conflict resolution trusts timestamps corrected by the
   WebDAV `Date` header. A malicious server can bias the winner; it cannot
   read content.
6. **Metadata.** Folder name, file count, and timing are visible. Users who
   need to hide the existence of the app should rename the remote folder and
   consider a dedicated WebDAV account.

## Out of scope

- Protection against a compromised OS or a hardware keylogger.
- Deniable encryption.
- Multi-user sharing with per-entry keys (v1 is single-user).
- Post-quantum cryptography.

## Reporting

See [SECURITY.md](../SECURITY.md). Please do not open a public issue for a
vulnerability.
