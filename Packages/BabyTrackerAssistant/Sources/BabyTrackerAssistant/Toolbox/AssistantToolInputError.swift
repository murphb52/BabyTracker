/// Sent back to the model so it can correct its request.
struct AssistantToolInputError: Error, Equatable {
    let message: String
}
