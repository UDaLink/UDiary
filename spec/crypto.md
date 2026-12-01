# Cryptography v1

## Summary

| Item | Value |
| --- | --- |
| KDF | Argon2id, version 0x13 (19) |
| Default cost | m = 65536 KiB, t = 3, p = 1, salt = 16 random bytes |
| Cipher | AES-256-GCM, 12-byte nonce, 16-byte tag |
| Key lifetime | Derived once per unlock, held in memory, mirrored in Keychain |
| Keychain class | `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly` |
| Passphrase normalization | Unicode NFKC (`precomposedStringWithCanonicalMapping`) |

The same key encrypts every envelope in a library. Per-file uniqueness comes
from a fresh random nonce, and the AAD binds each ciphertext to its role.

## Envelope

All encrypted blobs — cloud files and the backup payload — use one byte
layout:

```
offset  size  field
0       4     magic "UDY1" (55 44 59 31)
4       1     kdf id (1 = argon2id)
5       4     m, KiB, little-endian u32
9       4     t, little-endian u32
13      4     p, little-endian u32
17      1     salt length (16)
18      n     salt
18+n    12    nonce
30+n    c     ciphertext (same length as plaintext)
…       16    GCM tag
```

`fixedHeaderLength` = 18 bytes before the salt.

### AAD

```
aad = header_bytes[0 .. 18+n) || UTF8(context)
```

The header includes the magic, KDF id, cost parameters, salt; it excludes the
nonce. Any change to the header, or moving a ciphertext to another context,
fails authentication.

### Contexts

| Context | Used for |
| --- | --- |
| `udiary:v1:index` | `meta/index.enc` |
| `udiary:v1:notebooks` | `meta/notebooks.enc` |
| `udiary:v1:tags` | `meta/tags.enc` |
| `udiary:v1:backup` | `payload.enc` inside `.udiary` |
| `udiary:v1:entry:<uuid>` | `entries/xx/<uuid>.enc` |

The entry context uses the lowercase UUID with hyphens, exactly as in the
file name.

## Passphrase handling

- Empty or whitespace-only passphrases are rejected before KDF.
- NFKC normalization happens before UTF-8 encoding, so a passphrase typed on
  iOS, Android, HarmonyOS, and Windows derives the same key.
- The derived key is 32 bytes (AES-256).
- The passphrase itself is never stored. The Keychain stores the derived key
  so background sync can continue while the UI is locked.
- The KDF salt and cost parameters are stored in `meta/kdf.json` (plaintext)
  and mirrored in the local database. `meta/kdf.json` contains no secret.

## What the server learns

- The number of entries and their approximate sizes.
- When each entry last changed.
- The library's random ID and schema version.
- Nothing about notebook names, tag names, dates, or text: those live only
  inside ciphertext.

File names are UUIDs. The directory shard is the first two hex characters of
the UUID, so the remote tree reveals no ordering or grouping.

## Failure behavior

- Wrong passphrase → Argon2 derives a different key → GCM tag mismatch →
  `CryptoError.authenticationFailed`. The app reports a wrong passphrase and
  never retries silently.
- Tampered header, truncated file, or swapped context → authentication
  failure; the file is treated as corrupt, not decrypted.
- Missing Keychain item → `launchState.locked`; the user must type the
  passphrase again.

## Non-goals in v1

- No key rotation. Changing the passphrase requires re-encrypting the library;
  it is planned for a later schema.
- No recovery code in the UI yet. The crypto layer exposes one, but v1 does
  not offer it during onboarding, to avoid implying a safety net that is not
  fully tested.
- No compression before encryption (the backup ZIP stores entries).
