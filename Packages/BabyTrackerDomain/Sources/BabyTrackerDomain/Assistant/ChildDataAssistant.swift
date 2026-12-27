/// Answers free-form questions about one child's logged events.
///
/// Implementations keep a conversation so follow-up questions work.
@MainActor
public protocol ChildDataAssistant: AnyObject {
    /// `onProgress` reports which kinds of event are being looked at.
    func ask(
        _ question: String,
        context: AssistantContext,
        onProgress: @escaping @MainActor (Set<BabyEventKind>) -> Void
    ) async throws -> AssistantReply

    func startNewConversation()
}
