# 0005 — End-to-end encryption is mandatory, not optional

Status: accepted (2026-11-30)

## Context

WebDAV storage is rented from a provider. A diary is among the most sensitive
things a person owns. Optional encryption inevitably becomes "off" for most
users, and a plaintext cloud copy is one misconfiguration away from exposure.

## Decision

Every cloud file and every backup payload is encrypted on the device with
AES-256-GCM, using a key derived from the diary passphrase via Argon2id.

- No plaintext entry, notebook name, or tag name ever leaves the device.
- Remote file names are UUIDs; the tree is sharded by UUID prefix.
- `manifest.json` and `meta/kdf.json` are the only plaintext files, and they
  contain only schema, library ID, and KDF parameters.
- Losing the passphrase means losing cloud and backup data. The UI says so
  before the first entry is written.

## Consequences

- Web search, server-side rendering, and provider-side recovery are impossible
  by design.
- The app must handle key availability for background sync; the derived key is
  kept in the Keychain with `AfterFirstUnlockThisDeviceOnly`.
- Password strength matters; onboarding copy points to a password manager.
- Future features (sharing, web access) must be designed around client-side
  keys, not bolted onto a plaintext backend.
