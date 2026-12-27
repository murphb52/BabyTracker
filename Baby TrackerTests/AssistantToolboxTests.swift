import BabyTrackerAssistant
import BabyTrackerDomain
import Foundation
import Testing

@MainActor
struct AssistantToolboxTests {
    private let toolbox = AssistantToolbox()

    @Test
    func findReturnsTimesAmountsAndNotes() throws {
        let outcome = try run("find_events", ["kinds": ["medication"], "search_text": "calpol"])

        #expect(!outcome.result.isError)
        #expect(outcome.result.content.contains("2026-06-09 08:00 (Tue) medication Calpol, 2.5 ml"))
        #expect(outcome.result.content.contains("after the jabs"))
        #expect(outcome.evidence == [AssistantEvidence(kinds: [.medication], range: nil, matchCount: 1)])
    }

    @Test
    func notesAreNeitherSentNorSearchedWhenTurnedOff() throws {
        let shown = try run("find_events", ["kinds": ["medication"]], includesNotes: false)
        let searched = try run("find_events", ["kinds": ["medication"], "search_text": "jabs"], includesNotes: false)

        #expect(!shown.result.content.contains("jabs"))
        #expect(searched.result.content == "Nothing logged matches.")
    }

    @Test
    func resultsNeverContainIdentifiers() throws {
        let events = try AssistantFixtures.events()
        let content = try run("find_events", ["kinds": ["medication", "bottle_feed"]]).result.content

        for event in events {
            #expect(!content.contains(event.id.uuidString))
        }
        #expect(!content.contains(AssistantFixtures.childID.uuidString))
        #expect(!content.contains(AssistantFixtures.userID.uuidString))
    }

    @Test
    func summaryReportsTotalsInTheCaregiversUnit() throws {
        let outcome = try run(
            "summarise_events",
            ["kinds": ["bottle_feed"], "start_date": "2026-06-10", "end_date": "2026-06-10"]
        )

        #expect(outcome.result.content.contains("Bottles: 1, total 120 mL"))
        #expect(outcome.result.content.contains("includes today"))
    }

    @Test
    func hiddenKindsAreNotSearched() throws {
        let outcome = try run("find_events", ["kinds": ["medication"]], enabledKinds: [.bottleFeed])

        #expect(outcome.result.content.contains("Nothing logged matches."))
        #expect(outcome.result.content.contains("Hidden in the app's settings, so not searched: medication"))
    }

    @Test(arguments: [
        ["kinds": JSONValue.array([])],
        ["kinds": ["weight"]],
        ["kinds": ["sleep"], "start_date": "2026-02-30", "end_date": "2026-03-01"],
        ["kinds": ["sleep"], "start_date": "2026-03-02", "end_date": "2026-03-01"],
        ["kinds": ["sleep"], "start_date": "2026-03-01"],
    ])
    func badInputComesBackAsAnErrorToCorrect(input: [String: JSONValue]) throws {
        let outcome = try run("find_events", input)

        #expect(outcome.result.isError)
        #expect(outcome.evidence.isEmpty)
    }

    private func run(
        _ name: String,
        _ input: [String: JSONValue],
        includesNotes: Bool = true,
        enabledKinds: Set<BabyEventKind> = Set(BabyEventKind.allCases)
    ) throws -> AssistantToolOutcome {
        toolbox.run(
            AssistantFixtures.call(name, input),
            context: AssistantFixtures.context(
                events: try AssistantFixtures.events(),
                includesNotes: includesNotes,
                enabledKinds: enabledKinds
            )
        )
    }
}

extension JSONValue: @retroactive ExpressibleByStringLiteral, @retroactive ExpressibleByArrayLiteral {
    public init(stringLiteral value: String) {
        self = .string(value)
    }

    public init(arrayLiteral elements: JSONValue...) {
        self = .array(elements)
    }
}
