# Scenario: deletion meets an edit

Setup: entry E synced at rev 2 on A and B.

1. A deletes E at 10:05 → `deleted_at` set, tombstone, rev 3.
2. B edits E at 10:07 → rev 3, dirty.
3. A syncs: index marks E deleted at rev 3.
4. B syncs:
   - Remote tombstone (rev 3) is newer than B's base rev 2.
   - B's local edit is also rev 3 with a later timestamp.
   - The engine records a conflict instead of dropping B's text.
5. B's conflict list offers "keep local" (restore E with the edit) or
   "keep cloud" (accept deletion). The tombstone remains in the index until
   the conflict is resolved.

Expected: deletion never silently destroys a newer edit.
