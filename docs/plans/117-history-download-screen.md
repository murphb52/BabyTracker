# 117 — History download screen

GitHub issue: #297. Builds on #296 (plan 116). Follows from #294 (plan 115).

## Goal

When an update makes the app download its history again, explain the wait and keep the phone awake until it finishes.

## Problem

The first sync after updating to #294 downloads each child's whole history once. With months of data this takes a long time, nothing explains the wait, and the phone keeps locking. Locking pauses the download.

It isn't a one-off. Any update that adds a synced record type causes the same download.

The app also forgets that it is partway through. The first saved page marks the zone as up to date with the current record types, so a second launch can't tell that most of the history is still missing.

## Approach

1. **Remember an unfinished download.** Add an optional `historyDownloadRecordCount` to the zone's saved sync position. It holds how many records have been downloaded so far, and is cleared with the last page.
2. **Report progress.** The sync engine works out progress from the records already stored for each zone, because iCloud doesn't give a total. It reports after every page.
3. **Decide what to show.** `HistoryDownloadPresenter` holds the screen's state. The screen only opens at launch, or from the debug option, so it can't interrupt someone who is using the app.
4. **Screen.** `HistoryDownloadView` replaces the main screens while the download runs. It has a progress bar and a skip button, and "Try again" if the download stops. It closes by itself.
5. **Stay awake.** `AppRootView` turns off the idle timer only while the screen is showing and downloading.
6. **Debug option.** "Download History Again" in Debug Options clears the saved record types, which is what an update does.

## Alternatives considered

- **Only keep the phone awake, with the small sync indicator.** Less work, but it doesn't explain the wait.
- **A screen that can't be skipped.** Simpler, but it would stop someone logging an event for several minutes.

## Things to know

- Events logged after skipping are saved straight away, but upload once the download finishes.
- Locking the phone by hand or switching apps still pauses the download. It resumes from the last saved page.
- Someone signed out of iCloud doesn't see the screen, because nothing can be downloaded.
- The new field is optional, so SwiftData migrates the store by itself. No CloudKit schema change is needed.

## Not included

- Making the download faster.
- New users, accepted invites and "Complete Refresh", which keep their current behaviour.

## Tests

- Sync engine: which histories count as unfinished, progress after each page, and resuming a download that was cut short.
- Storage: the new field is kept, and records are counted per zone.
- Presenter: opening, progress, failing, retrying, skipping and closing.
- App model: the screen opens at launch, closes when the sync finishes, and offers a retry when it fails.

- [x] Complete
