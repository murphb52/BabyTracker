import BabyTrackerAssistant
import BabyTrackerDomain
import Foundation
import Testing

extension StubbedNetworkTests {
    @MainActor
    struct ClaudeSessionTests {
        private static let toolUse = """
        {"stop_reason":"tool_use","content":[
          {"type":"thinking","thinking":"","signature":"sig=="},
          {"type":"something_new","value":1.5,"nested":{"n":null,"ok":true}},
          {"type":"tool_use","id":"toolu_1","name":"find_events","input":{"kinds":["medication"],"limit":3}}
        ]}
        """
        private static let answer = """
        {"stop_reason":"end_turn","content":[{"type":"text","text":"Yesterday at 08:00."}]}
        """

        @Test
        func sendsTheExpectedHeadersAndSettings() async throws {
            let session = makeSession([.init(body: Self.answer)])

            let output = try await session.send(.question("When?"))

            #expect(output.text == "Yesterday at 08:00.")
            let request = try #require(StubbedURLProtocol.requests.first)
            #expect(request.url?.absoluteString == "https://api.anthropic.com/v1/messages")
            #expect(request.value(forHTTPHeaderField: "x-api-key") == "test-key")
            #expect(request.value(forHTTPHeaderField: "anthropic-version") == "2026-10-21")
            #expect(request.value(forHTTPHeaderField: "anthropic-beta") == "server-side-fallback-2026-07-01")
            let body = try body(0)
            #expect(body["model"]?.stringValue == "claude-opus-5-6")
            #expect(body["fallbacks"]?.stringValue == "default")
            #expect(body["max_tokens"]?.intValue == 16_000)
            #expect(body["output_config"]?["effort"]?.stringValue == "medium")
            #expect(body["thinking"] == nil)
            #expect(body["tools"]?.arrayValue?.count == 4)
        }

        @Test
        func theSmallestModelIsSentWithoutFallbacks() async throws {
            let session = makeSession([.init(body: Self.answer)], model: .fastest)

            _ = try await session.send(.question("When?"))

            #expect(try body(0)["model"]?.stringValue == "claude-haiku-5-5")
            #expect(try body(0)["fallbacks"] == nil)
            #expect(StubbedURLProtocol.requests.first?.value(forHTTPHeaderField: "anthropic-beta") == nil)
        }

        @Test
        func replaysEarlierBlocksUnchangedAndOnlyAddsToTheTranscript() async throws {
            let session = makeSession([.init(body: Self.toolUse), .init(body: Self.answer)])

            let first = try await session.send(.question("When?"))
            _ = try await session.send(.toolResults([.init(callID: "toolu_1", content: "08:00")]))

            #expect(first.toolCalls.map(\.name) == ["find_events"])
            let sent = try #require(try body(1)["messages"]?.arrayValue)
            #expect(sent.count == 3)
            #expect(sent[0] == (try body(0)["messages"]?.arrayValue?.first))
            let received = try JSONDecoder().decode(JSONValue.self, from: Data(Self.toolUse.utf8))
            #expect(sent[1]["content"] == received["content"])
            #expect(sent[2]["content"]?.arrayValue?.first?["tool_use_id"]?.stringValue == "toolu_1")
            #expect(try body(0)["system"] == (try body(1)["system"]))
            #expect(try body(0)["tools"] == (try body(1)["tools"]))
        }

        @Test
        func rollingBackForgetsTheUnfinishedQuestion() async throws {
            let session = makeSession([
                .init(body: Self.answer), .init(status: 529), .init(body: Self.answer),
            ])

            _ = try await session.send(.question("One"))
            session.commit()
            await #expect(throws: AssistantError.overloaded) { try await session.send(.question("Two")) }
            session.rollback()
            _ = try await session.send(.question("Three"))

            let messages = try #require(try body(2)["messages"]?.arrayValue)
            #expect(messages.map { $0["role"]?.stringValue } == ["user", "assistant", "user"])
            #expect(messages.last?["content"]?.arrayValue?.first?["text"]?.stringValue == "Three")
        }

        @Test(arguments: [
            ("refusal", AssistantError.declined),
            ("max_tokens", AssistantError.incomplete),
            ("pause_turn", AssistantError.failed),
            ("something_new", AssistantError.failed),
        ])
        func unfinishedRepliesAreNeverShownAsAnswers(stopReason: String, expected: AssistantError) async throws {
            let body = #"{"stop_reason":"\#(stopReason)","content":[{"type":"text","text":"half"}]}"#
            let session = makeSession([.init(body: body)])

            await #expect(throws: expected) { try await session.send(.question("?")) }
        }

        @Test(arguments: [
            (401, AssistantError.invalidAPIKey),
            (402, AssistantError.noCredit),
            (403, AssistantError.noPermission),
            (404, AssistantError.noPermission),
            (429, AssistantError.rateLimited),
            (529, AssistantError.overloaded),
            (400, AssistantError.failed),
        ])
        func httpStatusesBecomeAssistantErrors(status: Int, expected: AssistantError) async throws {
            let session = makeSession([.init(status: status)])

            await #expect(throws: expected) { try await session.send(.question("?")) }
        }

        @Test
        func noConnectionIsReportedAsOffline() async throws {
            let session = makeSession([.init(error: .notConnectedToInternet)])

            await #expect(throws: AssistantError.offline) { try await session.send(.question("?")) }
        }

        @Test
        func checkingAKeyLooksUpTheChosenModelWithoutSendingData() async throws {
            let client = ClaudeAPIClient(session: StubbedURLProtocol.makeSession([.init()]))

            try await client.validate(apiKey: "test-key", model: .balanced)

            let request = try #require(StubbedURLProtocol.requests.first)
            #expect(request.url?.absoluteString == "https://api.anthropic.com/v1/models/claude-sonnet-5-6")
            #expect(request.httpMethod == "GET")
        }

        @Test
        func aWholeExchangeNeverSendsIdentifiers() async throws {
            let client = ClaudeAPIClient(session: StubbedURLProtocol.makeSession([
                .init(body: Self.toolUse), .init(body: Self.answer),
            ]))
            let conversation = AssistantConversation(session: ClaudeSession(
                client: client,
                apiKey: "test-key",
                model: .mostCapable,
                tools: AssistantToolbox().definitions
            ))
            let events = try AssistantFixtures.events()

            _ = try await conversation.ask(
                "When was the last Calpol?",
                context: AssistantFixtures.context(events: events, includesNotes: false),
                onProgress: { _ in }
            )

            let sent = StubbedURLProtocol.bodies.map { String(decoding: $0, as: UTF8.self) }.joined()
            #expect(sent.contains("Calpol"))
            #expect(!sent.contains("after the jabs"))
            #expect(!sent.contains(AssistantFixtures.childID.uuidString))
            #expect(!sent.contains(AssistantFixtures.userID.uuidString))
            for event in events {
                #expect(!sent.contains(event.id.uuidString))
            }
        }

        private func makeSession(
            _ responses: [StubbedURLProtocol.Response],
            model: AssistantModelChoice = .mostCapable
        ) -> ClaudeSession {
            ClaudeSession(
                client: ClaudeAPIClient(session: StubbedURLProtocol.makeSession(responses)),
                apiKey: "test-key",
                model: model,
                tools: AssistantToolbox().definitions
            )
        }

        private func body(_ index: Int) throws -> JSONValue {
            try JSONDecoder().decode(JSONValue.self, from: StubbedURLProtocol.bodies[index])
        }
    }
}
