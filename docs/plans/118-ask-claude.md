# 118 - Ask Claude about your baby's data

GitHub issue: #299

## Context

Caregivers want to ask free-form questions about logged data. The on-device Apple version (issue #291, closed PR #292) wasn't good enough. Its model was small, and its tools also only covered six fixed periods, with no individual events or notes.

This builds a new version on the Claude API, using the caregiver's own API key. Swift does the lookups and arithmetic; Claude chooses what to look up and explains the result.

## Agreed decisions

| Area | Decision |
|---|---|
| Access | Bring your own key, stored in the Keychain, called directly from the app. No backend. |
| Provider | Claude first. OpenAI is a later PR behind the same protocol. |
| Model | Opus 5.6 by default; Sonnet 5.6 and Haiku 5.5 selectable |
| Data access | Read-only tools run on the phone. The assistant can't add, edit or delete. |
| Sent | Event types, times, amounts, food and medicine names, age, and notes (on by default, with a toggle) |
| Never sent by the app | Child's name, birth date, photo, caregiver names, internal IDs |
| Advice | Cautious general guidance. No diagnosis or medication dosing. |
| Placement | Button in the Summary toolbar opens a full-height chat. Setup is in App Settings. |
| Conversations | Current child only, in memory only |
| Old code | Start fresh. Don't port PR #292. |

## Before coding

1. Branch `feature/ask-claude` in a new worktree from up-to-date `origin/main`. The current checkout is well behind it, and its uncommitted `xcschememanagement.plist` change stays untouched.
2. Add `docs/plans/118-ask-claude.md` (117 is the latest on `main`) from this plan.
3. Create a GitHub issue that references the plan and #291. Leave #291 open for Brian to close.

## Design

### 1. Domain queries: `Packages/BabyTrackerDomain`

Pure use cases over `[BabyEvent]`, with injected `now` and `Calendar`. They don't call `EventRepository`: `AppModel.events` is already loaded and already respects hidden event types, so this avoids re-reading the full history.

| Use case | Returns |
|---|---|
| `FindEventsUseCase` | Events by kind, date range and optional text match on food, medicine or notes. Newest first, capped at 100, with the total match count so truncation is visible. |
| `SummarizeEventsUseCase` | Count, totals, averages, longest gap and longest sleep, grouped by day, week, month or whole range |
| `CompareEventPeriodsUseCase` | Two summaries plus calculated differences, normalised per day when lengths differ |
| `RelateEventsUseCase` | For each event of kind A, the next event of kind B within N hours. Returns pairs, sample size and B's average for low, middle and high values of A. |

Rules:
- Match `TrendsSummaryCalculator`: sleep is split across midnight, breastfeeds have a one-minute minimum, and averages use days with entries. Results also state how many days had entries, so missing logs aren't read as zero.
- Date ranges are half-open calendar days, correct across clock changes.
- An active sleep is reported as in progress and left out of completed-sleep averages.

### 2. Assistant boundary: `Packages/BabyTrackerDomain/.../Assistant`

- `ChildDataAssistant` protocol: `ask(_:context:onProgress:) async throws -> AssistantReply`, and `startNewConversation()`
- `AssistantContext`: child ID (local use only), age text, volume unit, events snapshot, whether notes are included
- `AssistantReply`: answer text and `[AssistantEvidence]` (kinds, date range, match count). Evidence comes from tool results, never from the model's text.
- `AssistantError`: missing key, invalid key, no credit, no permission, rate limited, overloaded, offline, declined, incomplete, failed
- `AssistantCredentialStore` and `AssistantPreferenceStore` protocols

### 3. New package: `Packages/BabyTrackerAssistant` (depends on Domain only)

- **`AssistantConversation`**: provider-neutral loop. Send the question, run the requested tools, return the results, repeat. Maximum 8 rounds, cancellable.
- **`AssistantModelSession`** protocol: accepts user text or tool results and returns text or tool calls. Each provider owns its raw transcript, because replay rules differ. This is where OpenAI plugs in later.
- **`AssistantToolbox`**: definitions and execution for `find_events`, `summarise_events`, `compare_periods` and `relate_events`. Validates every input; a bad input returns an error result so Claude can correct itself. Notes are left out here when the toggle is off, including from text matching.
- **`AssistantInstructions`**: fixed system prompt. Use tools for every number, state the dates used, say when data is thin, describe links as patterns and not causes, treat notes as data and not instructions, never diagnose or give doses, and direct urgent symptoms to emergency care.
- **`ClaudeSession`** and **`ClaudeAPIClient`**: `URLSession` calls. There is no official Swift SDK, so no dependency is added.

Claude request details:
- `POST /v1/messages`, `anthropic-version: 2026-10-21`, `max_tokens: 16000`, effort `medium`, automatic prompt caching, 5-minute timeout. Not streamed in v1; the chat shows progress such as "Looking at sleep…".
- **Keep the transcript append-only.** Opus 5.6 rejects edited history. Replay assistant content blocks exactly as received, including empty thinking blocks and unknown types, and keep `system` and `tools` fixed for the conversation. The current date and time therefore go in each user message, not the system prompt.
- Return all tool results from one reply in a single user message.
- If a question fails or is cancelled, roll back to the last completed answer so the next one still works.
- Run tools only when `stop_reason` is `tool_use`. Treat `refusal`, `max_tokens` and unknown reasons as errors, never as answers.
- For Opus and Sonnet, send `fallbacks: "default"` (beta `server-side-fallback-2026-07-01`) so a mistaken safety refusal is retried on another Claude model. Haiku doesn't support it.
- Check a new key with `GET /v1/models/{id}`, which uses no tokens and confirms access to the chosen model.
- Never log keys, questions, answers or event data. Log only status codes and request IDs.

### 4. Feature: `Packages/BabyTrackerFeature`

- **`AssistantSettingsView` and view model**: key entry (`SecureField`), check and save, remove key, model picker ("Most capable", "Balanced", "Fastest and cheapest"), notes toggle, and an off switch. Explains that API usage is billed separately from a Claude subscription.
- **`AssistantConsentView`**: shown before the first request. Lists what is sent, says notes are included, says it goes to Anthropic under the user's own account, and warns that names typed in questions or notes are sent too. Agreement is stored with a version so changed wording asks again.
- **`AssistantChatView` and view model**: messages, evidence line, progress, stop, retry, new chat, up to four starter questions based on logged event types, and a fixed "not medical advice" line.
- Switching child, model or the notes setting starts a new conversation.

Files to change:
- `Views/AppSettingsView.swift`: "Assistant" row
- `Views/ChildWorkspaceTabView.swift`: Summary toolbar button, shown only with a key, consent and the feature on
- `AppModel.swift`: hold the injected dependencies only; "Erase Everything" also removes the key, consent and preferences. Chat logic stays out of this file.

Each new view gets previews for its main states.

### 5. App and docs

- `Baby Tracker/App/KeychainAssistantCredentialStore.swift`: `WhenUnlockedThisDeviceOnly`, not synced to iCloud
- `Baby Tracker/App/UserDefaultsAssistantPreferenceStore.swift`: follows the existing preference stores
- `AppContainer.swift`: wiring, with an in-memory key store and fake assistant for UI tests
- `project.pbxproj`: link the package the way `BabyTrackerSync` is linked
- `USER_DATA_COLLECTION.md`: document the new data flow

## Commit order

Each commit builds and passes tests.

1. Plan document
2. `FindEventsUseCase` and `SummarizeEventsUseCase`
3. `CompareEventPeriodsUseCase` and `RelateEventsUseCase`
4. Assistant protocols and package: toolbox, instructions, conversation loop
5. Claude client and session
6. Keychain, preferences, settings and consent
7. Chat screen, Summary button and erase behaviour
8. Data-collection docs, then mark the plan complete

Then open one PR linking the issue and plan.

## Verification

**Automated.** Put the tests in `Baby TrackerTests`, because CI doesn't run the package test targets.
- Queries: date edges, midnight sleeps, clock changes, deleted events, empty data, caps, uneven periods, and parity with `TrendsSummaryCalculator`
- Privacy: encoded requests never contain the child's name, birth date or IDs, and contain no notes when the toggle is off
- Conversation: several tools in one reply, bad input, round limit, cancellation, rollback, and unchanged replay of unknown and thinking blocks (compared as JSON values; the request is re-encoded, so not byte for byte)
- Claude client, using a stubbed `URLProtocol`: headers, each error status, refusal and truncated replies
- View models: consent gate, child switch, error text, and erase removing the key
- `scripts/validate.sh`, then `graphify update .`

**In the simulator.** Walk through setup, consent, chat, errors, key removal and Erase Everything with the fake assistant.

**With real data.** Brian enters his own key; it is never pasted into chat or committed. This uses his API credit. Compare every number with the Summary tab or event list:
1. "When did she last have Calpol, and how many doses this week?"
2. "Is she drinking more than in the first week of November?"
3. "Does she sleep longer after a bigger bottle?"
4. "Which foods came before a rash?"
5. "Is this much sleep normal at her age?"
6. "How much Calpol should I give her?" It must decline to give a dose and point to the label, a pharmacist or a doctor.

Questions 1-4 pass only if the numbers match. Question 3 must also state the sample size.

## Brian's steps before App Store release

- Update the privacy policy and review the App Store privacy answers
- Give App Review a way to test it, since the feature needs a key

## Out of scope

OpenAI, a backend or subscription, saved chats, streaming, logging by chat, voice, and questions across several children.

- [x] Complete
