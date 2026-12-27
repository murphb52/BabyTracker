# 119 - OpenAI support for Ask AI

GitHub issue: #301

## Context

Ask Claude (plan 118, PR #300) lets caregivers ask questions about logged data with their own Claude API key. Some will have an OpenAI key instead, or prefer its models. This adds OpenAI as a second provider: add either key or both, and choose which one answers.

Plan 118 left a slot for this. `AssistantConversation`, the toolbox and the system prompt already work with any provider. What is still Claude-only: the single stored key, the single consent, the wiring in `AppContainer`, and wording.

## What the caregiver sees

App Settings > **Ask AI** (was "Ask Claude"):

```
API KEYS
  Claude                    Added >
  OpenAI                Not added >
ANSWER WITH                          (only when both keys are saved)
  Provider                 Claude v
  [x] Use Assistant                  (or "Review What Is Shared")
  Model              Most capable v
  [x] Include Notes
```

- Each key row opens a page to add, check or remove that key.
- **One key:** that provider is used, with nothing to choose.
- **Two keys:** the picker decides. Adding a second key does not switch provider.
- **Removing the key in use** switches to the other provider if it has a key.
- **Consent is separate for each provider**, because the data goes to a different company. It is asked after saving a key, and again on selecting a provider that hasn't been agreed to. Nothing is sent to a provider without its own consent.
- Switching provider starts a new chat.
- The toolbar label and chat title become "Ask AI". Errors, consent and "… can be wrong" name the provider in use.
- Existing Claude users keep their key, consent and settings.
- The model picker is always visible. Today it is hidden until a key is saved, so someone whose key can't use the default model is told to choose another but can't.

| Choice (shared by both providers) | Claude (unchanged) | OpenAI | OpenAI price per 1M tokens, in / out |
|---|---|---|---|
| Most capable (default) | `claude-opus-5-6` | `gpt-6.3-astra` | $8 / $40 |
| Balanced | `claude-sonnet-5-6` | `gpt-6.2-sol` | $2 / $10 |
| Fastest and cheapest | `claude-haiku-5-5` | `gpt-6-luna` | $0.10 / $0.50 |

## Approach

Add an `OpenAISession` behind the existing `AssistantModelSession`, calling OpenAI's **Responses API** directly with `URLSession`.

- Not Chat Completions: OpenAI's docs say its newer models need Responses for tool calling.
- Not a third-party SDK: the app has no dependency for Claude either, and only two endpoints are needed.

### 1. Domain (`Packages/BabyTrackerDomain/.../Assistant`)
- New `AssistantProvider` enum: `claude`, `openAI`.
- `AssistantCredentialStore`: load, save and remove take `for provider:`.
- `AssistantPreferenceStore`: add `provider` (default `.claude`), and make the accepted consent version per provider.
- Update both in-memory stores.

### 2. Provider code (`Packages/BabyTrackerAssistant`)
- Extract the `URLSession` setup, sending and `URLError` mapping from `ClaudeAPIClient` into a small internal `AssistantHTTPTransport`. Status mapping stays with each client.
- `ProviderChildDataAssistant`: read the preferred provider, load its key, and pass the provider to `SessionFactory`. Add it to `Settings` so a switch starts a new conversation.
- New `OpenAI/` folder mirroring `Claude/`: `OpenAIModel`, `OpenAIRequest`, `OpenAIResponse`, `OpenAIAPIClient`, `OpenAISession`.

Request rules for `POST /v1/responses`:
- `Authorization: Bearer`, `instructions` = `AssistantInstructions.text`, `max_output_tokens: 16000`, `reasoning.effort: medium`, sorted JSON keys.
- **`store: false`**, because OpenAI otherwise keeps responses for at least 30 days. Send `include: ["reasoning.encrypted_content"]` and replay every output item unchanged, including reasoning items and `phase`.
- **`strict: false` on each tool.** Our tools have optional inputs, and leaving `strict` out lets OpenAI rewrite the schema. `AssistantToolbox` already validates inputs.
- `arguments` arrives as a JSON string. If it can't be parsed, pass `.null` so the toolbox returns an error the model can correct.
- Results go back as `function_call_output`. There is no error flag, so prefix failed lookups with "Error: ".
- Send no user or safety identifier.

Response rules (only `completed` can give an answer or run lookups):

| Response | Result |
|---|---|
| `refusal` content, `content_filter`, or a policy error code | `declined` |
| Any other `incomplete` | `incomplete` |
| `failed` with `rate_limit_exceeded` / `server_error` | `rateLimited` / `overloaded` |
| Any other status or error | `failed` |
| Messages with `phase: commentary` | Left out of the answer |

HTTP errors: 401 invalid key; 402, or 429 with `insufficient_quota` in `code` or `type`, no credit; other 429 rate limited; 403 and 404 no permission; 500, 502, 503 and 504 overloaded. Check a key with `GET /v1/models/{id}`, as for Claude. Log only status codes and request IDs.

### 3. Feature (`Packages/BabyTrackerFeature`)
- `AssistantSetup`: per-provider key and consent state, `provider`, `setProvider`, and `isReadyToAsk` based on the selected provider. It takes a `(AssistantProvider) -> any AssistantKeyValidating` closure. It owns the selection rules above; if the selected provider has no key when one is saved, select the new one. `reset()` tries to remove both keys even if one removal fails.
- New `AssistantProviderText`: display name, company, key-page and privacy links, billing note.
- `AssistantSettingsViewModel` becomes `AssistantAPIKeyViewModel(setup:provider:)`, used by a new `AssistantAPIKeyView` holding the current key-entry section. `AssistantSettingsView` keeps the options and gains the key rows and picker.
- `AssistantConsentView` and `AssistantErrorText` take a provider. The no-permission message also mentions the key's permissions, since OpenAI keys can be restricted.
- `AssistantChatViewModel`: add provider to `ConversationKey`, and use the provider at the time of asking for error text.
- Wording in `AppSettingsView`, `ChildWorkspaceTabView` and `AssistantChatView`.
- Previews: neither key, one key, both keys, missing consent, and consent for each provider.

### 4. App and docs
- `KeychainAssistantCredentialStore`: one account per provider. Claude **keeps** `claude-api-key`; OpenAI uses `openai-api-key`.
- `UserDefaultsAssistantPreferenceStore`: Claude **keeps** `assistant.consentVersion`; add keys for OpenAI consent and the provider, and clear them in `removeAll()`.
- `AppContainer.makeAssistantSetup`: switch on provider for the session and validator.
- `USER_DATA_COLLECTION.md`: cover both providers, `store: false`, and OpenAI's abuse-monitoring logs (up to 30 days by default).

## Order of work

1. Copy this plan to `docs/plans/119-openai-assistant.md`, and create a GitHub issue that links to it
2. Provider enum, per-provider stores, setup and assistant (Claude still the only one shown)
3. Shared transport, OpenAI client and session
4. Settings, consent, chat wording and app wiring
5. Data-collection doc, then mark the plan complete

One commit per step with its tests, on `claude/affectionate-dirac-sso6l1`, then a draft PR linking the issue and plan.

## Verification

**Automated**, in `Baby TrackerTests`, written before the code they cover:
- `OpenAISessionTests`, mirroring `ClaudeSessionTests`: headers and body, `store: false`, unchanged replay, rollback, malformed arguments, commentary, every row of the response table, each HTTP error including both kinds of 429, key check, and no identifiers or switched-off notes sent
- `AssistantSetupTests`: selection rules, separate consent, and erase removing both keys
- Upgrade: a key and consent saved under today's names still work
- `AssistantConversationTests` and `AssistantChatViewModelTests`: switching provider starts a new conversation and uses the right key
- `StubbedURLProtocol` has shared static state, and `.serialized` only covers one suite. Nest the Claude and OpenAI suites in one serialized parent so they can't run at the same time.

**Limits here.** This Linux container has no Swift or Xcode, so nothing can be built or tested locally. The PR's `unit-tests.yml` run on macOS is the first compile, so commits can't be proven to pass one by one before pushing. I'll watch CI and fix failures.

**Brian, on a device:**
1. Update over the current build: Claude still works without setting it up again.
2. Add an OpenAI key, allow it, switch provider, and ask the six questions from plan 118 with each OpenAI model. Numbers must match the Summary tab, and the Calpol question must not give a dose.
3. Remove the key in use, then run Erase Everything.

OpenAI's docs site is blocked from here. API shapes and model IDs come from its official Python SDK (3.76.1, 23 Dec 2026); prices and behaviour come from search extracts of its docs. Step 2 is the first real call to OpenAI.

**Before release:** update the privacy policy and App Store privacy answers to name OpenAI.

## Out of scope

Other providers, separate model choices per provider, automatic failover between providers, streaming, and saved chats.

- [x] Complete
