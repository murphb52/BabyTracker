import BabyTrackerDomain

public enum AssistantErrorText {
    public static func message(for error: Error) -> String {
        switch error as? AssistantError {
        case .missingAPIKey:
            "Add your Claude API key in App Settings."
        case .invalidAPIKey:
            "Claude didn't accept that API key. Check it in App Settings."
        case .noCredit:
            "Your Claude API account has no credit. Add some in the Claude Console."
        case .noPermission:
            "Your API key can't use this model. Choose another in App Settings."
        case .rateLimited:
            "You've reached your API rate limit. Wait a moment and try again."
        case .overloaded:
            "Claude is busy right now. Try again shortly."
        case .offline:
            "You appear to be offline."
        case .declined:
            "Claude couldn't answer that. For anything medical, speak to your GP or health visitor."
        case .incomplete:
            "The answer didn't finish. Try a narrower question."
        case .failed, nil:
            "Something went wrong. Please try again."
        }
    }
}
