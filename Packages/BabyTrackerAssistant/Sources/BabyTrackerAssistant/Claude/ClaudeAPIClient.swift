import BabyTrackerDomain
import Foundation

/// Talks to the Claude API over HTTPS. There is no official Swift SDK.
public struct ClaudeAPIClient: AssistantKeyValidating {
    private static let baseURL = URL(string: "https://api.anthropic.com/v1/")!
    private static let apiVersion = "2026-10-21"
    private static let fallbackBeta = "server-side-fallback-2026-07-01"

    private let transport: AssistantHTTPTransport

    public init(session: URLSession = ClaudeAPIClient.makeSession()) {
        transport = AssistantHTTPTransport(session: session)
    }

    public static func makeSession() -> URLSession {
        AssistantHTTPTransport.makeSession()
    }

    /// Looking a model up uses no tokens, and proves the key can use it.
    public func validate(apiKey: String, model: AssistantModelChoice) async throws {
        let request = makeRequest(path: "models/\(model.claudeModelID)", apiKey: apiKey)
        _ = try await send(request)
    }

    func createMessage(_ body: ClaudeRequest, apiKey: String) async throws -> ClaudeResponse {
        var request = makeRequest(path: "messages", apiKey: apiKey)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        if body.fallbacks != nil {
            request.setValue(Self.fallbackBeta, forHTTPHeaderField: "anthropic-beta")
        }

        let encoder = JSONEncoder()
        // A stable byte order keeps the earlier conversation identical from
        // one request to the next.
        encoder.outputFormatting = [.sortedKeys]
        request.httpBody = try encoder.encode(body)

        let data = try await send(request)
        do {
            return try JSONDecoder().decode(ClaudeResponse.self, from: data)
        } catch {
            throw AssistantError.failed
        }
    }

    private func makeRequest(path: String, apiKey: String) -> URLRequest {
        var request = URLRequest(url: Self.baseURL.appending(path: path))
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue(Self.apiVersion, forHTTPHeaderField: "anthropic-version")
        return request
    }

    private func send(_ request: URLRequest) async throws -> Data {
        try await transport.send(request, requestIDHeader: "request-id") { status, _ in
            Self.assistantError(forStatus: status)
        }
    }

    private static func assistantError(forStatus status: Int) -> AssistantError {
        switch status {
        case 401: .invalidAPIKey
        case 402: .noCredit
        case 403, 404: .noPermission
        case 429: .rateLimited
        case 500, 502, 503, 504, 529: .overloaded
        default: .failed
        }
    }
}
