/// One conversation with one provider's model.
///
/// Each provider keeps its own transcript, because the rules for replaying
/// earlier turns differ between them.
@MainActor
public protocol AssistantModelSession: AnyObject {
    func send(_ input: AssistantModelInput) async throws -> AssistantModelOutput
    /// Keeps everything sent and received so far.
    func commit()
    /// Forgets everything since the last commit, so a failed question does not
    /// leave the conversation half finished.
    func rollback()
}
