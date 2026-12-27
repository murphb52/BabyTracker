import BabyTrackerDomain

extension AssistantModelChoice {
    var openAIModelID: String {
        switch self {
        case .mostCapable: "gpt-6.3-astra"
        case .balanced: "gpt-6.2-sol"
        case .fastest: "gpt-6-luna"
        }
    }
}
