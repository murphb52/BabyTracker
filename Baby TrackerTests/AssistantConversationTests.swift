import BabyTrackerAssistant
import BabyTrackerDomain
import Foundation
import Testing

@MainActor
struct AssistantConversationTests {
    private let lookup = AssistantModelOutput(toolCalls: [
        AssistantFixtures.call("find_events", ["kinds": ["medication"]], id: "a"),
        AssistantFixtures.call("find_events", ["kinds": ["bottle_feed"]], id: "b"),
    ])

    @Test
    func runsEveryLookupAndReturnsTheResultsTogether() async throws {
        let session = ScriptedModelSession([.success(lookup), .success(.init(text: "Yesterday at 08:00."))])
        var progress: [Set<BabyEventKind>] = []

        let reply = try await AssistantConversation(session: session).ask(
            "When was the last Calpol?",
            context: try context(),
            onProgress: { progress.append($0) }
        )

        #expect(reply.text == "Yesterday at 08:00.")
        #expect(reply.evidence.map(\.kinds) == [[.medication], [.bottleFeed]])
        #expect(progress == [[.medication], [.bottleFeed]])
        #expect(session.commitCount == 1)
        guard case let .toolResults(results) = session.inputs.last else {
            Issue.record("Expected tool results")
            return
        }
        #expect(results.map(\.callID) == ["a", "b"])
    }

    @Test
    func theFirstMessageCarriesTheTimeAgeAndUnit() async throws {
        let session = ScriptedModelSession([.success(.init(text: "Hello."))])

        _ = try await AssistantConversation(session: session).ask("Hi", context: try context(), onProgress: { _ in })

        guard case let .question(text) = session.inputs.first else {
            Issue.record("Expected a question")
            return
        }
        #expect(text.contains("Now: Wednesday 2026-06-10 18:00"))
        #expect(text.contains("Baby's age: 5 months, 12 days"))
        #expect(text.contains("Volume unit: mL"))
        #expect(text.hasSuffix("Hi"))
    }

    @Test
    func givesUpAndRollsBackAfterTooManyLookups() async throws {
        let session = ScriptedModelSession(
            Array(repeating: .success(lookup), count: AssistantConversation.maximumRounds)
        )

        await #expect(throws: AssistantError.incomplete) {
            try await AssistantConversation(session: session).ask("?", context: try context(), onProgress: { _ in })
        }
        #expect(session.rollbackCount == 1)
        #expect(session.commitCount == 0)
    }

    @Test
    func aFailedRequestRollsBack() async throws {
        let session = ScriptedModelSession([.success(lookup), .failure(AssistantError.overloaded)])

        await #expect(throws: AssistantError.overloaded) {
            try await AssistantConversation(session: session).ask("?", context: try context(), onProgress: { _ in })
        }
        #expect(session.rollbackCount == 1)
    }

    @Test
    func aNewConversationStartsWhenTheChildModelOrNotesSettingChanges() async throws {
        let credentials = InMemoryAssistantCredentialStore(apiKeys: [.claude: "test-key", .openAI: "other-key"])
        let preferences = InMemoryAssistantPreferenceStore()
        var sessionCount = 0
        var sessionKeys: [String] = []
        let assistant = ProviderChildDataAssistant(
            credentialStore: credentials,
            preferenceStore: preferences,
            makeSession: { _, apiKey, _, _ in
                sessionCount += 1
                sessionKeys.append(apiKey)
                return ScriptedModelSession(Array(repeating: .success(.init(text: "ok")), count: 4))
            }
        )
        let events = try AssistantFixtures.events()
        func ask(_ context: AssistantContext) async throws {
            _ = try await assistant.ask("?", context: context, onProgress: { _ in })
        }

        try await ask(AssistantFixtures.context(events: events))
        try await ask(AssistantFixtures.context(events: events))
        #expect(sessionCount == 1)

        try await ask(AssistantFixtures.context(childID: UUID(), events: events))
        preferences.modelChoice = .fastest
        try await ask(AssistantFixtures.context(events: events))
        try await ask(AssistantFixtures.context(events: events, includesNotes: false))
        #expect(sessionCount == 4)

        assistant.startNewConversation()
        try await ask(AssistantFixtures.context(events: events, includesNotes: false))
        #expect(sessionCount == 5)

        preferences.provider = .openAI
        try await ask(AssistantFixtures.context(events: events, includesNotes: false))
        #expect(sessionCount == 6)
        #expect(sessionKeys.last == "other-key")
    }

    @Test
    func askingWithoutAKeyFailsBeforeAnythingIsSent() async throws {
        let assistant = ProviderChildDataAssistant(
            credentialStore: InMemoryAssistantCredentialStore(),
            preferenceStore: InMemoryAssistantPreferenceStore(),
            makeSession: { _, _, _, _ in
                Issue.record("No session should be made")
                return ScriptedModelSession([])
            }
        )

        await #expect(throws: AssistantError.missingAPIKey) {
            try await assistant.ask("?", context: try context(), onProgress: { _ in })
        }
    }

    @Test
    func ageIsGivenInMonthsAndDays() {
        let calendar = AssistantFixtures.calendar
        let birth = AssistantFixtures.date(day: 1, hour: 23)

        #expect(ChildAgeDescription.make(birthDate: birth, now: AssistantFixtures.now, calendar: calendar) == "9 days")
        #expect(ChildAgeDescription.make(
            birthDate: calendar.date(byAdding: .month, value: -5, to: birth)!,
            now: AssistantFixtures.now,
            calendar: calendar
        ) == "5 months, 9 days")
    }

    private func context() throws -> AssistantContext {
        AssistantFixtures.context(events: try AssistantFixtures.events())
    }
}
