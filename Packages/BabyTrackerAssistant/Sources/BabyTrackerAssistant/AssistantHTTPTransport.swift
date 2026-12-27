import BabyTrackerDomain
import Foundation
import os

/// Sends one provider's requests over HTTPS.
///
/// Keys, questions, answers and event data are never logged: only status codes
/// and request IDs.
struct AssistantHTTPTransport: Sendable {
    private let session: URLSession
    private let logger = Logger(subsystem: "com.adappt.BabyTracker", category: "Assistant")

    init(session: URLSession) {
        self.session = session
    }

    /// Nothing is cached on disk, and a slow answer is given five minutes.
    static func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 300
        configuration.timeoutIntervalForResource = 300
        return URLSession(configuration: configuration)
    }

    /// `errorForStatus` turns a provider's failed reply into an error.
    func send(
        _ request: URLRequest,
        requestIDHeader: String,
        errorForStatus: (Int, Data) -> AssistantError
    ) async throws -> Data {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError {
            throw Self.assistantError(for: error)
        }

        guard let response = response as? HTTPURLResponse else { throw AssistantError.failed }
        guard (200..<300).contains(response.statusCode) else {
            let host = request.url?.host() ?? "unknown"
            let requestID = response.value(forHTTPHeaderField: requestIDHeader) ?? "none"
            logger.error(
                "Request to \(host, privacy: .public) failed: \(response.statusCode) \(requestID, privacy: .public)"
            )
            throw errorForStatus(response.statusCode, data)
        }
        return data
    }

    private static func assistantError(for error: URLError) -> Error {
        switch error.code {
        case .cancelled:
            CancellationError()
        case .notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .cannotConnectToHost,
             .dataNotAllowed, .internationalRoamingOff:
            AssistantError.offline
        default:
            AssistantError.failed
        }
    }
}
