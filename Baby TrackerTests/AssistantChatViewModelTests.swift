import BabyTrackerDomain
import BabyTrackerFeature
import Foundation
import Testing

@MainActor
struct AssistantChatViewModelTests {
    @Test
    func showsTheAnswerWithItsEvidence() async throws {
        let viewModel = try makeViewModel()
        viewModel.draft = "How many bottles?"

        viewModel.sendDraft()
        await viewModel.waitForAnswer()

        #expect(viewModel.messages.map(\.kind) == [.question, .answer])
        #expect(viewModel.messages.last?.evidence.first?.matchCount == 4)
        #expect(viewModel.draft.isEmpty)
        #expect(!viewModel.isAnswering)
    }

    @Test
    func aFailedQuestionExplainsAndCanBeRetried() async throws {
        let viewModel = try makeViewModel()

        viewModel.send("please fail")
        await viewModel.waitForAnswer()

        #expect(viewModel.messages.last?.text == AssistantErrorText.message(for: AssistantError.overloaded, provider: .claude))
        #expect(viewModel.retryQuestion == "please fail")
    }

    @Test
    func stoppingPutsTheQuestionBack() async throws {
        let viewModel = try makeViewModel()

        viewModel.send("How many bottles?")
        viewModel.stop()
        await viewModel.waitForAnswer()

        #expect(viewModel.messages.isEmpty)
        #expect(viewModel.draft == "How many bottles?")
        #expect(!viewModel.isAnswering)
    }

    @Test
    func changingChildClearsTheChat() async throws {
        var childID = AssistantFixtures.childID
        let events = try AssistantFixtures.events()
        let viewModel = AssistantChatViewModel(
            setup: .preview(isReady: true),
            makeContext: { AssistantFixtures.context(childID: childID, events: events) }
        )
        viewModel.send("How many bottles?")
        await viewModel.waitForAnswer()

        viewModel.refreshConversation()
        #expect(viewModel.messages.count == 2)

        childID = UUID()
        viewModel.refreshConversation()
        #expect(viewModel.messages.isEmpty)
    }

    @Test
    func changingProviderClearsTheChat() async throws {
        let setup = AssistantSetup.preview(keys: [.claude, .openAI], consented: [.claude, .openAI])
        let events = try AssistantFixtures.events()
        let viewModel = AssistantChatViewModel(
            setup: setup,
            makeContext: { AssistantFixtures.context(events: events) }
        )
        viewModel.send("How many bottles?")
        await viewModel.waitForAnswer()

        setup.setProvider(.openAI)
        viewModel.refreshConversation()

        #expect(viewModel.messages.isEmpty)
    }

    @Test
    func nothingIsSentUntilSetUp() throws {
        let viewModel = AssistantChatViewModel(
            setup: .preview(),
            makeContext: { AssistantFixtures.context(events: []) }
        )

        viewModel.send("How many bottles?")

        #expect(viewModel.messages.isEmpty)
    }

    @Test
    func starterQuestionsMatchWhatHasBeenLogged() throws {
        #expect(AssistantStarterQuestions.make(loggedKinds: []).isEmpty)
        #expect(AssistantStarterQuestions.make(loggedKinds: [.medication]).count == 1)
        #expect(AssistantStarterQuestions.make(loggedKinds: Set(BabyEventKind.allCases)).count == 4)
    }

    @Test
    func theEvidenceLineNamesWhatWasLookedUp() {
        let calendar = AssistantFixtures.calendar
        let range = EventDateRange(
            firstDay: AssistantFixtures.date(day: 1, hour: 9),
            lastDay: AssistantFixtures.date(day: 7, hour: 9),
            calendar: calendar
        )

        let line = AssistantEvidenceText.line(
            for: AssistantEvidence(kinds: [.bottleFeed], range: range, matchCount: 1),
            calendar: calendar
        )

        #expect(line.hasPrefix("Based on 1 entry for bottle feeds, "))
        #expect(line.contains("1") && line.contains("7"))
    }

    private func makeViewModel() throws -> AssistantChatViewModel {
        let events = try AssistantFixtures.events()
        return AssistantChatViewModel(
            setup: .preview(isReady: true),
            makeContext: { AssistantFixtures.context(events: events) }
        )
    }
}
