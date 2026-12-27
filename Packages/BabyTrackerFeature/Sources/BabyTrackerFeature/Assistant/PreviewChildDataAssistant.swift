import BabyTrackerDomain
import Foundation

/// A stand-in for previews and UI tests. Nothing leaves the device. A question
/// containing "fail" shows the error state.
@MainActor
public final class PreviewChildDataAssistant: ChildDataAssistant {
    public init() {}

    public func ask(
        _ question: String,
        context: AssistantContext,
        onProgress: @escaping @MainActor (Set<BabyEventKind>) -> Void
    ) async throws -> AssistantReply {
        onProgress([.bottleFeed])
        try await Task.sleep(for: .seconds(1))
        if question.localizedCaseInsensitiveContains("fail") {
            throw AssistantError.overloaded
        }
        return AssistantReply(
            text: "This is a sample answer. Your baby had 4 bottles today, 480 mL in total.",
            evidence: [AssistantEvidence(
                kinds: [.bottleFeed],
                range: EventDateRange(firstDay: context.now, lastDay: context.now, calendar: context.calendar),
                matchCount: 4
            )]
        )
    }

    public func startNewConversation() {}
}
