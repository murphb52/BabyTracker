import BabyTrackerDomain
import Foundation

/// What the screens say about each provider.
public enum AssistantProviderText {
    public static func name(_ provider: AssistantProvider) -> String {
        switch provider {
        case .claude: "Claude"
        case .openAI: "OpenAI"
        }
    }

    /// Who receives the data.
    static func company(_ provider: AssistantProvider) -> String {
        switch provider {
        case .claude: "Anthropic"
        case .openAI: "OpenAI"
        }
    }

    static func recipient(_ provider: AssistantProvider) -> String {
        switch provider {
        case .claude: "Anthropic, the company that makes Claude"
        case .openAI: "OpenAI, the company that makes ChatGPT"
        }
    }

    static func billingNote(_ provider: AssistantProvider) -> String {
        let subscription = switch provider {
        case .claude: "a Claude Pro or Max subscription"
        case .openAI: "a ChatGPT subscription"
        }
        return "Use your own \(name(provider)) API key. Each question is billed to your API account, "
            + "which is separate from \(subscription)."
    }

    static func keyPageTitle(_ provider: AssistantProvider) -> String {
        switch provider {
        case .claude: "Get a key from the Claude Console"
        case .openAI: "Get a key from the OpenAI Platform"
        }
    }

    static func keyPage(_ provider: AssistantProvider) -> URL {
        switch provider {
        case .claude: URL(string: "https://platform.claude.com/settings/keys")!
        case .openAI: URL(string: "https://platform.openai.com/api-keys")!
        }
    }

    static func privacyPolicy(_ provider: AssistantProvider) -> URL {
        switch provider {
        case .claude: URL(string: "https://www.anthropic.com/legal/privacy")!
        case .openAI: URL(string: "https://openai.com/policies/privacy-policy/")!
        }
    }
}
