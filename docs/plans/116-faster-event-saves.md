# 116 — Faster event saves

GitHub issue: #295. Builds on #294 (plan 115). Related: #255 and items 5 to 7 of #279.

## Goal

Saving an event should feel instant, however much history there is.

## Problem

Every save reloads the whole event history and rebuilds the data for every screen on the main thread, then does it again when the sync finishes. With 5,092 made-up events over 300 days, timed on Linux:

- The week strip took 900 to 1,050 ms. It searched the days from the first one for every event, so the cost grew with the square of the history.
- The Summary "today" figures took about 150 ms. They asked the calendar about every event, for each of the last eight days.

## Approach

1. **Week strip.** Work out the day boundaries once and find each event's first day with a binary search. Older days stay visible, so no lookback limit is needed for speed.
2. **"Today" figures.** Compare event times with each day's boundaries instead of asking the calendar about every event.
3. **Keep the loaded history.** `AppModel` keeps the events it loaded. After a save, edit, delete or undo it reads back only the event that changed. Moving between days and changing the filter reuse the same events.
4. **Notice synced changes.** The sync engine counts each time a sync changes the stored events. The history is reloaded whenever that count has moved, so it doesn't matter which sync brought the change or who started it. A sync also downloads the records this phone has just uploaded, and those don't count. "Complete Refresh" always reloads.
5. **Measure on a real phone.** Log how long the steps of a save, a refresh and a sync take, and the longest time the main thread was blocked. They appear in the in-app log under "Performance".

No work was needed to avoid redrawing when nothing changed: `@Observable` already ignores a value equal to the current one. A test covers it.

Saving stays immediate and on the main thread, so the sheet still closes only once the event is stored.

## What the logs will decide

- If "history" is slow, load it in the background next.
- If a sync blocks the main thread, look at moving its processing off it.

## Not included

- Background loading of the history, and moving sync off the main thread.

## Tests

- Strip: sleep over several days, a clock change, and events after today.
- "Today" figures: the logging streak and events at midnight.
- App model: which actions reload the history, and that synced changes always appear.
- Sync engine: the count moves for a new or edited event, but not for this phone's own uploads.
- Stall monitor: it reports blocking work that starts straight after it does.

- [x] Complete
