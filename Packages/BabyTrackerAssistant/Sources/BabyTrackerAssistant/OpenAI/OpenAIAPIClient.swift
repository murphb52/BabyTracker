import BabyTrackerDomain
import Foundation

/// Talks to the OpenAI API over HTTPS. There is no official Swift SDK.
public struct OpenAIAPIClient: AssistantKeyValidating {
    private struct ErrorBody: Decodable {
        struct Detail: Decodable {
            let code: String?
            let type: String?
        }

        let error: Detail
    }

    private static let baseURL = URL(string: "https://api.openai.com/v1/")!

    private let transport: AssistantHTTPTransport

    public init(session: URLSession = OpenAIAPIClient.makeSession()) {
        transport = AssistantHTTPTransport(session: session)
    }

    public static func makeSession() -> URLSession {
        AssistantHTTPTransport.makeSession()
    }

    /// Looking a model up uses no tokens, and proves the key can use it.
    public func validate(apiKey: String, model: AssistantModelChoice) async throws {
        let request = makeRequest(path: "models/\(model.openAIModelID)", apiKey: apiKey)
        _ = try await send(request)
    }

    func createResponse(_ body: OpenAIRequest, apiKey: String) async throws -> OpenAIResponse {
        var request = makeRequest(path: "responses", apiKey: apiKey)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "content-type")

        let encoder = JSONEncoder()
        // A stable byte order keeps the earlier conversation identical from
        // one request to the next, so it can be cached.
        encoder.outputFormatting = [.sortedKeys]
        request.httpBody = try encoder.encode(body)

        let data = try await send(request)
        do {
            return try JSONDecoder().decode(OpenAIResponse.self, from: data)
        } catch {
            throw AssistantError.failed
        }
    }

    private func makeRequest(path: String, apiKey: String) -> URLRequest {
        var request = URLRequest(url: Self.baseURL.appending(path: path))
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "authorization")
        return request
    }

    private func send(_ request: URLRequest) async throws -> Data {
        try await transport.send(request, requestIDHeader: "x-request-id") { status, data in
            Self.assistantError(forStatus: status, body: data)
        }
    }

    private static func assistantError(forStatus status: Int, body: Data) -> AssistantError {
        switch status {
        case 401: .invalidAPIKey
        case 402: .noCredit
        case 403, 404: .noPermission
        // OpenAI also answers "no credit left" with 429.
        case 429: isOutOfCredit(body) ? .noCredit : .rateLimited
        case 500, 502, 503, 504: .overloaded
        default: .failed
        }
    }

    private static func isOutOfCredit(_ body: Data) -> Bool {
        let detail = try? JSONDecoder().decode(ErrorBody.self, from: body).error
        return detail?.code == "insufficient_quota" || detail?.type == "insufficient_quota"
    }
}
