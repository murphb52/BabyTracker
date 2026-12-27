import BabyTrackerDomain
import Foundation

/// Runs one conversation: sends a question, carries out the lookups the model
/// asks for, and repeats until it answers. It works with any provider.
@MainActor
public final class AssistantConversation {
    public static let maximumRounds = 8

    private let session: any AssistantModelSession
    private let toolbox: AssistantToolbox

    public init(session: any AssistantModelSession, toolbox: AssistantToolbox = AssistantToolbox()) {
        self.session = session
        self.toolbox = toolbox
    }

    public func ask(
        _ question: String,
        context: AssistantContext,
        onProgress: @escaping @MainActor (Set<BabyEventKind>) -> Void
    ) async throws -> AssistantReply {
        do {
            let reply = try await answer(question, context: context, onProgress: onProgress)
            session.commit()
            return reply
        } catch {
            session.rollback()
            throw error
        }
    }

    private func answer(
        _ question: String,
        context: AssistantContext,
        onProgress: @escaping @MainActor (Set<BabyEventKind>) -> Void
    ) async throws -> AssistantReply {
        var input = AssistantModelInput.question(prompt(for: question, context: context))
        var evidence: [AssistantEvidence] = []

        for _ in 0..<Self.maximumRounds {
            try Task.checkCancellation()
            let output = try await session.send(input)
            try Task.checkCancellation()

            guard !output.toolCalls.isEmpty else {
                guard !output.text.isEmpty else { throw AssistantError.incomplete }
                return AssistantReply(text: output.text, evidence: evidence)
            }

            let results = output.toolCalls.map { call in
                onProgress(toolbox.kinds(for: call))
                let outcome = toolbox.run(call, context: context)
                evidence += outcome.evidence.filter { !evidence.contains($0) }
                return outcome.result
            }
            input = .toolResults(results)
        }

        throw AssistantError.incomplete
    }

    /// The date and time go with each question, not in the system prompt,
    /// which must not change during a conversation.
    private func prompt(for question: String, context: AssistantContext) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = context.calendar
        formatter.timeZone = context.calendar.timeZone
        formatter.dateFormat = "EEEE yyyy-MM-dd HH:mm"

        return """
        <context>
        Now: \(formatter.string(from: context.now))
        Baby's age: \(context.ageDescription ?? "not recorded")
        Volume unit: \(context.volumeUnit.shortTitle)
        </context>

        \(question)
        """
    }
}
