import BabyTrackerDomain
import Foundation
import Observation

/// The chat on screen. It is kept in memory only, and cleared when the child,
/// the provider, the model or the notes setting changes.
@MainActor
@Observable
public final class AssistantChatViewModel {
    private struct ConversationKey: Equatable {
        let childID: UUID
        let provider: AssistantProvider
        let model: AssistantModelChoice
        let includesNotes: Bool
    }

    public private(set) var messages: [AssistantChatMessage] = []
    public private(set) var isAnswering = false
    public private(set) var progressText = ""
    public var draft = ""

    @ObservationIgnored let setup: AssistantSetup
    @ObservationIgnored private let makeContext: @MainActor () -> AssistantContext?
    @ObservationIgnored private var conversationKey: ConversationKey?
    @ObservationIgnored private var task: Task<Void, Never>?

    public init(
        setup: AssistantSetup,
        messages: [AssistantChatMessage] = [],
        makeContext: @escaping @MainActor () -> AssistantContext?
    ) {
        self.setup = setup
        self.messages = messages
        self.makeContext = makeContext
    }

    public var canSend: Bool {
        !isAnswering && !trimmedDraft.isEmpty
    }

    /// Set when the last question failed, so it can be asked again.
    public var retryQuestion: String? {
        guard !isAnswering, messages.last?.kind == .error else { return nil }
        return messages.last { $0.kind == .question }?.text
    }

    public var starterQuestions: [String] {
        AssistantStarterQuestions.make(loggedKinds: Set(makeContext()?.events.map(\.kind) ?? []))
    }

    public var calendar: Calendar {
        makeContext()?.calendar ?? .autoupdatingCurrent
    }

    /// Call when the chat appears.
    public func refreshConversation() {
        guard let context = makeContext() else { return }
        let key = conversationKey(for: context)
        if let conversationKey, conversationKey != key {
            clear()
        }
        conversationKey = key
    }

    public func sendDraft() {
        guard canSend else { return }
        let question = trimmedDraft
        draft = ""
        send(question)
    }

    public func send(_ question: String) {
        guard !isAnswering, setup.isReadyToAsk else { return }
        refreshConversation()
        guard let context = makeContext() else { return }

        // Errors name whoever was asked, even if the choice changes meanwhile.
        let provider = setup.provider
        messages.append(AssistantChatMessage(kind: .question, text: question))
        isAnswering = true
        progressText = "Thinking…"

        let previous = task
        task = Task {
            // A stopped question must finish rolling back before the next one
            // is added to the conversation.
            await previous?.value
            guard !Task.isCancelled else { return }
            do {
                let reply = try await setup.assistant.ask(question, context: context) { [weak self] kinds in
                    guard !kinds.isEmpty else { return }
                    self?.progressText = "Looking at \(AssistantKindText.list(kinds))…"
                }
                guard !Task.isCancelled else { return }
                messages.append(AssistantChatMessage(kind: .answer, text: reply.text, evidence: reply.evidence))
            } catch {
                // A stopped question has already been tidied up.
                guard !Task.isCancelled else { return }
                messages.append(AssistantChatMessage(kind: .error, text: AssistantErrorText.message(for: error, provider: provider)))
            }
            isAnswering = false
        }
    }

    public func retry() {
        guard let retryQuestion else { return }
        send(retryQuestion)
    }

    /// Stops waiting and puts the question back so it can be edited.
    public func stop() {
        guard isAnswering else { return }
        task?.cancel()
        isAnswering = false
        if messages.last?.kind == .question {
            draft = messages.removeLast().text
        }
    }

    public func startNewConversation() {
        clear()
        setup.assistant.startNewConversation()
    }

    /// Lets tests wait for the answer.
    public func waitForAnswer() async {
        await task?.value
    }

    private var trimmedDraft: String {
        draft.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func clear() {
        task?.cancel()
        isAnswering = false
        messages = []
        draft = ""
    }

    private func conversationKey(for context: AssistantContext) -> ConversationKey {
        ConversationKey(
            childID: context.childID,
            provider: setup.provider,
            model: setup.modelChoice,
            includesNotes: context.includesNotes
        )
    }
}
