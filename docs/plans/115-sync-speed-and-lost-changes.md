# 115 — Faster sync, and changes that went missing

GitHub issue: #293. Builds on #286 (plan 113). Covers items 1 and 2 of #279.

## Goal

Keep sync quick as history grows, and make sure an edit on one phone always reaches the other.

## Problem

With around 10 months of data each sync takes many seconds and freezes the app.

- Looking up one record's sync state or CloudKit metadata loaded the whole table, once per record.
- Each pulled record was saved to disk up to three times.
- Pull-to-refresh on Events downloaded the entire history.
- Linking the iCloud account marked the user profile as pending on every refresh, so every sync uploaded it.

Some changes were also lost:

- An edit made while the same record was uploading was marked as synced when that upload finished.
- Records of a type this version doesn't know were skipped, and the change token moved past them for good.
- One unreadable record failed the whole pull, on every refresh.
- Pulled child, user and membership records could replace a local edit that hadn't been uploaded.

## Approach

1. **Lookups.** Fetch single records with predicates. Load only records that aren't up to date for the status summary. Index `id` and `lastSyncedAt` on events and presets, and `storageKey` on metadata.
2. **Saves.** Add `performBatch` to `SyncStateRepository`. The engine wraps each downloaded page and each uploaded batch in it, so each is saved once.
3. **Pull-to-refresh.** Events uses the normal incremental refresh. "Complete Refresh" stays in iCloud Sync settings.
4. **User profile.** `linkLocalUser` does nothing when the account is already linked. Each child has its own zone, so the profile is now sent along with the user's own pending membership.
5. **Edits during an upload.** Keep the local value each upload was built from. Mark the record as synced only if it still has that value.
6. **Unknown record types.** Store the record types the app understood next to the change token. When the list changes, fetch the zone from the start once.
7. **Unreadable records.** Log and skip a record that fails domain validation. Request a record again by ID if CloudKit lists it but can't deliver it. Storage errors still stop the pull. Memberships are saved without the "exactly one owner" check, because records can arrive in any order.
8. **Pending local edits.** Keep a pending child unless the remote one is newer. Keep a pending user or membership, which have no edit date. Upload the child's `updatedAt` so the comparison works.
9. **Membership repair.** Upload only what is pending instead of the whole zone. The whole-zone upload went over CloudKit's 400-record limit on longer histories and marked everything as synced.

## Things to know

- The first sync after updating downloads each child's history once. This also brings back records skipped earlier.
- The new indexes and the new anchor field are additive, so SwiftData migrates the store by itself. No CloudKit schema change is needed: `Child.updatedAt` is already in `cloudkit-schema.txt`.

## Not included

- Combining queued refreshes, and background time for uploads.
- Moving sync off the main actor.
- The view-side work in #279.

## Tests

- Repository tests against in-memory SwiftData for lookups, batching, metadata and account linking.
- Engine tests for each lost-change case.

- [x] Complete
