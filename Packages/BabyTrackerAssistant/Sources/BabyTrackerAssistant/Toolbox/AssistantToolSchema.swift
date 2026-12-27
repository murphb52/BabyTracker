import BabyTrackerDomain

/// The four read-only lookups offered to the model.
enum AssistantToolSchema {
    static let kindNames: [(name: String, kind: BabyEventKind)] = [
        ("bottle_feed", .bottleFeed),
        ("breast_feed", .breastFeed),
        ("sleep", .sleep),
        ("nappy", .nappy),
        ("food", .food),
        ("medication", .medication),
        ("bath", .bath),
    ]

    static let definitions = [
        AssistantToolDefinition(
            name: "find_events",
            description: "Lists individual logged events, newest first, with times, amounts and notes. "
                + "Use it for when something last happened, or to find something by name or in notes. "
                + "Omit the dates to search everything.",
            inputSchema: object(
                [
                    "kinds": kinds,
                    "start_date": date("First day to include."),
                    "end_date": date("Last day to include."),
                    "search_text": string("Only events whose food name, medicine name or notes contain this."),
                    "limit": integer("Most events to return, up to 100. Defaults to 20."),
                ],
                required: ["kinds"]
            )
        ),
        AssistantToolDefinition(
            name: "summarise_events",
            description: "Counts, totals, daily averages, longest gap and longest sleep for a date range, "
                + "optionally split by day, week or month. At most 62 groups.",
            inputSchema: object(
                [
                    "kinds": kinds,
                    "start_date": date("First day to include."),
                    "end_date": date("Last day to include."),
                    "group_by": .object([
                        "type": .string("string"),
                        "enum": .array(["day", "week", "month", "whole_range"].map(JSONValue.string)),
                        "description": .string("Defaults to whole_range."),
                    ]),
                ],
                required: ["kinds", "start_date", "end_date"]
            )
        ),
        AssistantToolDefinition(
            name: "compare_periods",
            description: "Totals two date ranges and calculates how the daily averages changed.",
            inputSchema: object(
                [
                    "kinds": kinds,
                    "current_start": date("First day of the later period."),
                    "current_end": date("Last day of the later period."),
                    "earlier_start": date("First day of the earlier period."),
                    "earlier_end": date("Last day of the earlier period."),
                ],
                required: ["kinds", "current_start", "current_end", "earlier_start", "earlier_end"]
            )
        ),
        AssistantToolDefinition(
            name: "relate_events",
            description: "Pairs each event of one kind with the next event of another kind, for questions like "
                + "whether bigger bottles are followed by longer sleeps. Sizes are millilitres for bottles and "
                + "minutes for sleeps and breast feeds.",
            inputSchema: object(
                [
                    "first_kind": kind("The earlier event, for example bottle_feed."),
                    "second_kind": kind("The event that follows it, for example sleep."),
                    "start_date": date("First day to include."),
                    "end_date": date("Last day to include."),
                    "within_hours": integer("How soon the second must follow. 1 to 24, defaults to 3."),
                ],
                required: ["first_kind", "second_kind", "start_date", "end_date"]
            )
        ),
    ]

    private static var kinds: JSONValue {
        .object([
            "type": .string("array"),
            "items": kind(nil),
            "description": .string("Which kinds of event to look at."),
        ])
    }

    private static func kind(_ description: String?) -> JSONValue {
        var schema: [String: JSONValue] = [
            "type": .string("string"),
            "enum": .array(kindNames.map { .string($0.name) }),
        ]
        schema["description"] = description.map(JSONValue.string)
        return .object(schema)
    }

    private static func date(_ description: String) -> JSONValue {
        string("\(description) Format YYYY-MM-DD.")
    }

    private static func string(_ description: String) -> JSONValue {
        .object(["type": .string("string"), "description": .string(description)])
    }

    private static func integer(_ description: String) -> JSONValue {
        .object(["type": .string("integer"), "description": .string(description)])
    }

    private static func object(_ properties: [String: JSONValue], required: [String]) -> JSONValue {
        .object([
            "type": .string("object"),
            "properties": .object(properties),
            "required": .array(required.map(JSONValue.string)),
            "additionalProperties": .bool(false),
        ])
    }
}
