import BabyTrackerAssistant
import Foundation

/// Plays back a fixed list of model turns and records what it was sent.
@MainActor
final class ScriptedModelSession: AssistantModelSession {
    private var turns: [Result<AssistantModelOutput, Error>]
    private(set) var inputs: [AssistantModelInput] = []
    private(set) var commitCount = 0
    private(set) var rollbackCount = 0

    init(_ turns: [Result<AssistantModelOutput, Error>]) {
        self.turns = turns
    }

    func send(_ input: AssistantModelInput) async throws -> AssistantModelOutput {
        inputs.append(input)
        return try turns.removeFirst().get()
    }

    func commit() {
        commitCount += 1
    }

    func rollback() {
        rollbackCount += 1
    }
}
