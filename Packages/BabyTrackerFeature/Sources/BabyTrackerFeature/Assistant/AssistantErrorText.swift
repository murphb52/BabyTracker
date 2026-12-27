import BabyTrackerDomain

public enum AssistantErrorText {
    public static func message(for error: Error, provider: AssistantProvider) -> String {
        let name = AssistantProviderText.name(provider)
        return switch error as? AssistantError {
        case .missingAPIKey:
            "Add your \(name) API key in App Settings."
        case .invalidAPIKey:
            "\(name) didn't accept that API key. Check it in App Settings."
        case .noCredit:
            "Your \(name) API account has no credit. Add some in its billing settings."
        case .noPermission:
            "Your API key can't use this model. Check the key's permissions, or choose another model."
        case .rateLimited:
            "You've reached your API rate limit. Wait a moment and try again."
        case .overloaded:
            "\(name) is busy right now. Try again shortly."
        case .offline:
            "You appear to be offline."
        case .declined:
            "\(name) couldn't answer that. For anything medical, speak to your GP or health visitor."
        case .incomplete:
            "The answer didn't finish. Try a narrower question."
        case .failed, nil:
            "Something went wrong. Please try again."
        }
    }
}
