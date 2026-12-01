# Scenario: two devices edit the same entry

Setup: entry E exists on both devices at rev 2, `updated_at = 10:00`.

1. Device A edits at 10:05 → local rev 3, dirty.
2. Device B edits at 10:07 → local rev 3, dirty.
3. B syncs first: uploads E (rev 3, 10:07), index rev 3.
4. A syncs:
   - Remote index has E rev 3, newer than A's base rev 2.
   - A downloads E and finds its own `updated_at` (10:05) is older than the
     remote (10:07), with server-date correction.
   - E keeps the 10:07 body. A's 10:05 body is written to `conflicts`.
   - A's local copy becomes clean at rev 3.
5. Conflict list shows both versions on A. Choosing "keep local" rewrites E
   with A's body, bumps rev to 4, marks dirty; the next sync publishes it.
   Choosing "keep cloud" just closes the conflict.

Expected: no text is lost; the newer edit is active without user action.
