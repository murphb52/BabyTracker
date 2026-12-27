import BabyTrackerDomain
import Foundation

/// Runs the model's lookups against the events on the phone. Every tool only
/// reads.
@MainActor
public struct AssistantToolbox {
    public init() {}

    public var definitions: [AssistantToolDefinition] {
        AssistantToolSchema.definitions
    }

    /// Which kinds a request is about, for showing progress.
    public func kinds(for call: AssistantToolCall) -> Set<BabyEventKind> {
        let names = (call.input["kinds"]?.arrayValue ?? [])
            + [call.input["first_kind"], call.input["second_kind"]].compactMap { $0 }
        let wanted = Set(names.compactMap(\.stringValue))
        return Set(AssistantToolSchema.kindNames.filter { wanted.contains($0.name) }.map(\.kind))
    }

    public func run(_ call: AssistantToolCall, context: AssistantContext) -> AssistantToolOutcome {
        do {
            let (text, evidence) = try output(for: call, context: context)
            let hidden = kinds(for: call).subtracting(context.enabledKinds)
            let hiddenNote = hidden.isEmpty ? "" : "\n\nHidden in the app's settings, so not searched: "
                + AssistantToolSchema.kindNames.filter { hidden.contains($0.kind) }.map(\.name).joined(separator: ", ")
            return AssistantToolOutcome(
                result: AssistantToolResult(callID: call.id, content: text + hiddenNote),
                evidence: evidence
            )
        } catch {
            return AssistantToolOutcome(
                result: AssistantToolResult(callID: call.id, content: message(for: error), isError: true),
                evidence: []
            )
        }
    }

    private func output(
        for call: AssistantToolCall,
        context: AssistantContext
    ) throws -> (String, [AssistantEvidence]) {
        let input = AssistantToolInput(value: call.input, calendar: context.calendar)
        let text = AssistantToolText(context: context)
        let events = context.events.filter { context.enabledKinds.contains($0.kind) }

        switch call.name {
        case "find_events":
            let kinds = try input.kinds()
            let range = try input.optionalRange(from: "start_date", to: "end_date")
            let result = try FindEventsUseCase().execute(.init(
                events: events,
                kinds: kinds,
                range: range,
                searchText: input.text("search_text"),
                searchesNotes: context.includesNotes,
                limit: input.integer("limit", default: 20, in: 1...FindEventsUseCase.maximumLimit)
            ))
            return (
                text.events(result),
                [AssistantEvidence(kinds: kinds, range: range, matchCount: result.totalMatchCount)]
            )

        case "summarise_events":
            let kinds = try input.kinds()
            let range = try input.range(from: "start_date", to: "end_date")
            let groups = try SummarizeEventsUseCase().execute(.init(
                events: events,
                kinds: kinds,
                range: range,
                grouping: try input.grouping(),
                now: context.now,
                calendar: context.calendar
            ))
            let count = groups.reduce(0) { $0 + $1.statistics.eventCount }
            return (
                text.summary(groups, kinds: kinds),
                [AssistantEvidence(kinds: kinds, range: range, matchCount: count)]
            )

        case "compare_periods":
            let kinds = try input.kinds()
            let current = try input.range(from: "current_start", to: "current_end")
            let earlier = try input.range(from: "earlier_start", to: "earlier_end")
            let result = try CompareEventPeriodsUseCase().execute(.init(
                events: events,
                kinds: kinds,
                current: current,
                earlier: earlier,
                now: context.now,
                calendar: context.calendar
            ))
            return (
                text.comparison(result, current: current, earlier: earlier, kinds: kinds),
                [
                    AssistantEvidence(kinds: kinds, range: current, matchCount: result.current.eventCount),
                    AssistantEvidence(kinds: kinds, range: earlier, matchCount: result.earlier.eventCount),
                ]
            )

        case "relate_events":
            let first = try input.kind("first_kind")
            let second = try input.kind("second_kind")
            let range = try input.range(from: "start_date", to: "end_date")
            let result = try RelateEventsUseCase().execute(.init(
                events: events,
                firstKind: first,
                secondKind: second,
                range: range,
                withinMinutes: input.integer("within_hours", default: 3, in: 1...24) * 60
            ))
            return (
                text.relationship(result),
                [AssistantEvidence(kinds: [first, second], range: range, matchCount: result.pairs.count)]
            )

        default:
            throw AssistantToolInputError(message: "There is no tool called \(call.name).")
        }
    }

    private func message(for error: Error) -> String {
        if let inputError = error as? AssistantToolInputError {
            return inputError.message
        }
        if error as? SummarizeEventsUseCase.Failure == .tooManyGroups {
            return "Too many groups. Use a coarser group_by or a shorter date range."
        }
        return "The lookup failed."
    }
}
