import BabyTrackerAssistant
import BabyTrackerDomain
import Foundation
import Testing

extension StubbedNetworkTests {
    @MainActor
    struct OpenAISessionTests {
        private static let toolUse = #"""
        {"status":"completed","output":[
          {"type":"reasoning","id":"rs_1","summary":[],"encrypted_content":"secret=="},
          {"type":"something_new","value":1.5,"nested":{"n":null,"ok":true}},
          {"type":"message","id":"msg_1","role":"assistant","status":"completed","phase":"commentary",
           "content":[{"type":"output_text","text":"Let me look.","annotations":[]}]},
          {"type":"function_call","id":"fc_1","call_id":"call_1","name":"find_events",
           "arguments":"{\"kinds\":[\"medication\"],\"limit\":3,\"start_date\":null}"}
        ]}
        """#
        private static let answer = """
        {"status":"completed","output":[
          {"type":"reasoning","id":"rs_2","summary":[]},
          {"type":"message","role":"assistant","phase":"commentary",
           "content":[{"type":"output_text","text":"Checking. "}]},
          {"type":"message","role":"assistant","phase":"final_answer",
           "content":[{"type":"output_text","text":"Yesterday at 08:00."}]}
        ]}
        """

        @Test
        func sendsTheExpectedHeadersAndSettings() async throws {
            let session = makeSession([.init(body: Self.answer)])

            let output = try await session.send(.question("When?"))

            #expect(output.text == "Yesterday at 08:00.")
            let request = try #require(StubbedURLProtocol.requests.first)
            #expect(request.url?.absoluteString == "https://api.openai.com/v1/responses")
            #expect(request.value(forHTTPHeaderField: "authorization") == "Bearer test-key")
            let body = try body(0)
            #expect(body["model"]?.stringValue == "gpt-6.3-astra")
            #expect(body["store"] == .bool(false))
            #expect(body["include"] == .array([.string("reasoning.encrypted_content")]))
            #expect(body["max_output_tokens"]?.intValue == 16_000)
            #expect(body["reasoning"]?["effort"]?.stringValue == "medium")
            #expect(body["instructions"]?.stringValue == AssistantInstructions.text)
            let tools = try #require(body["tools"]?.arrayValue)
            #expect(tools.count == 4)
            #expect(tools.allSatisfy { $0["type"]?.stringValue == "function" && $0["strict"] == .bool(false) })
            #expect(body["user"] == nil)
            #expect(body["safety_identifier"] == nil)
        }

        @Test(arguments: [
            (AssistantModelChoice.balanced, "gpt-6.2-sol"),
            (AssistantModelChoice.fastest, "gpt-6-luna"),
        ])
        func eachChoiceHasItsOwnModel(choice: AssistantModelChoice, id: String) async throws {
            let session = makeSession([.init(body: Self.answer)], model: choice)

            _ = try await session.send(.question("When?"))

            #expect(try body(0)["model"]?.stringValue == id)
        }

        @Test
        func replaysEveryOutputItemUnchangedBeforeTheResults() async throws {
            let session = makeSession([.init(body: Self.toolUse), .init(body: Self.answer)])

            let first = try await session.send(.question("When?"))
            _ = try await session.send(.toolResults([
                .init(callID: "call_1", content: "08:00"),
                .init(callID: "call_2", content: "kinds is required.", isError: true),
            ]))

            let call = try #require(first.toolCalls.first)
            #expect(call.id == "call_1")
            #expect(call.name == "find_events")
            // A null argument means the same as one left out.
            #expect(call.input == .object(["kinds": .array([.string("medication")]), "limit": .int(3)]))
            let sent = try #require(try body(1)["input"]?.arrayValue)
            #expect(sent.count == 7)
            #expect(sent[0] == (try body(0)["input"]?.arrayValue?.first))
            let received = try JSONDecoder().decode(JSONValue.self, from: Data(Self.toolUse.utf8))
            #expect(Array(sent[1...4]) == received["output"]?.arrayValue)
            #expect(sent[5]["type"]?.stringValue == "function_call_output")
            #expect(sent[5]["call_id"]?.stringValue == "call_1")
            #expect(sent[5]["output"]?.stringValue == "08:00")
            #expect(sent[6]["output"]?.stringValue == "Error: kinds is required.")
        }

        @Test
        func argumentsThatCannotBeReadAreLeftForTheToolboxToRefuse() async throws {
            let body = #"{"status":"completed","output":[{"type":"function_call","call_id":"c","name":"find_events","arguments":"{oops"}]}"#
            let session = makeSession([.init(body: body)])

            let output = try await session.send(.question("?"))

            #expect(output.toolCalls.first?.input == .null)
        }

        @Test
        func rollingBackForgetsTheUnfinishedQuestion() async throws {
            let session = makeSession([
                .init(body: Self.answer), .init(status: 503), .init(body: Self.answer),
            ])

            _ = try await session.send(.question("One"))
            session.commit()
            await #expect(throws: AssistantError.overloaded) { try await session.send(.question("Two")) }
            session.rollback()
            _ = try await session.send(.question("Three"))

            let items = try #require(try body(2)["input"]?.arrayValue)
            #expect(items.count == 5)
            #expect(items.last?["content"]?.arrayValue?.first?["text"]?.stringValue == "Three")
        }

        @Test(arguments: [
            (#"{"status":"completed","output":[{"type":"message","content":[{"type":"refusal","refusal":"No."}]}]}"#, AssistantError.declined),
            (#"{"status":"incomplete","incomplete_details":{"reason":"content_filter"},"output":[]}"#, AssistantError.declined),
            (#"{"status":"incomplete","incomplete_details":{"reason":"max_output_tokens"},"output":[]}"#, AssistantError.incomplete),
            (#"{"status":"failed","error":{"code":"bio_policy"},"output":[]}"#, AssistantError.declined),
            (#"{"status":"failed","error":{"code":"misalignment_policy_violation"},"output":[]}"#, AssistantError.declined),
            (#"{"status":"failed","error":{"code":"rate_limit_exceeded"},"output":[]}"#, AssistantError.rateLimited),
            (#"{"status":"failed","error":{"code":"server_error"},"output":[]}"#, AssistantError.overloaded),
            (#"{"status":"cancelled","output":[]}"#, AssistantError.failed),
            (#"{"status":"something_new","output":[]}"#, AssistantError.failed),
            (#"not json"#, AssistantError.failed),
        ])
        func unfinishedRepliesAreNeverShownAsAnswers(body: String, expected: AssistantError) async throws {
            let session = makeSession([.init(body: body)])

            await #expect(throws: expected) { try await session.send(.question("?")) }
        }

        @Test(arguments: [
            (401, "{}", AssistantError.invalidAPIKey),
            (402, "{}", AssistantError.noCredit),
            (403, "{}", AssistantError.noPermission),
            (404, "{}", AssistantError.noPermission),
            (429, "{}", AssistantError.rateLimited),
            (429, #"{"error":{"code":"rate_limit_exceeded","type":"requests"}}"#, AssistantError.rateLimited),
            (429, #"{"error":{"code":"insufficient_quota"}}"#, AssistantError.noCredit),
            (429, #"{"error":{"code":null,"type":"insufficient_quota"}}"#, AssistantError.noCredit),
            (503, "{}", AssistantError.overloaded),
            (400, "{}", AssistantError.failed),
        ])
        func httpStatusesBecomeAssistantErrors(status: Int, body: String, expected: AssistantError) async throws {
            let session = makeSession([.init(status: status, body: body)])

            await #expect(throws: expected) { try await session.send(.question("?")) }
        }

        @Test
        func noConnectionIsReportedAsOffline() async throws {
            let session = makeSession([.init(error: .notConnectedToInternet)])

            await #expect(throws: AssistantError.offline) { try await session.send(.question("?")) }
        }

        @Test
        func checkingAKeyLooksUpTheChosenModelWithoutSendingData() async throws {
            let client = OpenAIAPIClient(session: StubbedURLProtocol.makeSession([.init()]))

            try await client.validate(apiKey: "test-key", model: .balanced)

            let request = try #require(StubbedURLProtocol.requests.first)
            #expect(request.url?.absoluteString == "https://api.openai.com/v1/models/gpt-6.2-sol")
            #expect(request.httpMethod == "GET")
        }

        @Test
        func aWholeExchangeNeverSendsIdentifiers() async throws {
            let client = OpenAIAPIClient(session: StubbedURLProtocol.makeSession([
                .init(body: Self.toolUse), .init(body: Self.answer),
            ]))
            let conversation = AssistantConversation(session: OpenAISession(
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
        ) -> OpenAISession {
            OpenAISession(
                client: OpenAIAPIClient(session: StubbedURLProtocol.makeSession(responses)),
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
