import BabyTrackerDomain
import Foundation

/// The app's assistant. It keeps one conversation, and starts a fresh one when
/// the child, the provider, the model or the notes setting changes.
@MainActor
public final class ProviderChildDataAssistant: ChildDataAssistant {
    public typealias SessionFactory = @MainActor (
        _ provider: AssistantProvider,
        _ apiKey: String,
        _ model: AssistantModelChoice,
        _ tools: [AssistantToolDefinition]
    ) -> any AssistantModelSession

    private struct Settings: Equatable {
        let childID: UUID
        let provider: AssistantProvider
        let apiKey: String
        let model: AssistantModelChoice
        let includesNotes: Bool
    }

    private let credentialStore: any AssistantCredentialStore
    private let preferenceStore: any AssistantPreferenceStore
    private let makeSession: SessionFactory
    private var conversation: AssistantConversation?
    private var settings: Settings?

    public init(
        credentialStore: any AssistantCredentialStore,
        preferenceStore: any AssistantPreferenceStore,
        makeSession: @escaping SessionFactory
    ) {
        self.credentialStore = credentialStore
        self.preferenceStore = preferenceStore
        self.makeSession = makeSession
    }

    public func ask(
        _ question: String,
        context: AssistantContext,
        onProgress: @escaping @MainActor (Set<BabyEventKind>) -> Void
    ) async throws -> AssistantReply {
        let provider = preferenceStore.provider
        guard let apiKey = credentialStore.loadAPIKey(for: provider) else { throw AssistantError.missingAPIKey }
        let current = Settings(
            childID: context.childID,
            provider: provider,
            apiKey: apiKey,
            model: preferenceStore.modelChoice,
            includesNotes: context.includesNotes
        )

        let toolbox = AssistantToolbox()
        let conversation = if current == settings, let conversation = self.conversation {
            conversation
        } else {
            AssistantConversation(
                session: makeSession(provider, apiKey, current.model, toolbox.definitions),
                toolbox: toolbox
            )
        }
        self.conversation = conversation
        settings = current

        return try await conversation.ask(question, context: context, onProgress: onProgress)
    }

    public func startNewConversation() {
        conversation = nil
        settings = nil
    }
}
