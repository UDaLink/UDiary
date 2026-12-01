# Scenario: import a backup into a non-empty library

Setup: local library has notebook N1 and entry E1. Backup contains N1 (same
UUID), entry E1 with an older body, entry E2 (new), and tag "Travel" that
locally exists as "travel".

1. User picks the `.udiary` file and enters the passphrase.
2. Manifest is read; wrong passphrase fails GCM authentication and nothing is
   written.
3. Payload is decrypted in memory.
4. Tags merge by normalized name: "travel" and "Travel" become one tag with
   the older ID.
5. E1: backup copy is older, local copy stays. No conflict is created.
6. E2: inserted.
7. N1 already exists by UUID: name and sort index merge by `updated_at`.
8. One SQLite transaction commits everything; a failure rolls back all of it.

Expected: import is additive, idempotent, and never deletes local content.
