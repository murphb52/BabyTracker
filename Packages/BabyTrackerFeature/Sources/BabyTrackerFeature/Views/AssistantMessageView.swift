import BabyTrackerDomain
import SwiftUI

struct AssistantMessageView: View {
    let message: AssistantChatMessage
    let calendar: Calendar

    var body: some View {
        switch message.kind {
        case .question:
            Text(message.text)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Color.accentColor.opacity(0.15), in: .rect(cornerRadius: 18))
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.leading, 40)
        case .answer:
            VStack(alignment: .leading, spacing: 8) {
                Text(formattedAnswer)
                    .textSelection(.enabled)

                ForEach(Array(message.evidence.enumerated()), id: \.offset) { _, evidence in
                    Label(
                        AssistantEvidenceText.line(for: evidence, calendar: calendar),
                        systemImage: "doc.text.magnifyingglass"
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .error:
            Label(message.text, systemImage: "exclamationmark.triangle")
                .foregroundStyle(.red)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// Bold and italics are shown. Line breaks are kept as written.
    private var formattedAnswer: AttributedString {
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace
        )
        return (try? AttributedString(markdown: message.text, options: options))
            ?? AttributedString(message.text)
    }
}

#Preview {
    ScrollView {
        VStack(spacing: 16) {
            AssistantMessageView(
                message: AssistantChatMessage(kind: .question, text: "How many bottles today?"),
                calendar: .current
            )
            AssistantMessageView(
                message: AssistantChatMessage(
                    kind: .answer,
                    text: "**4 bottles** today, 480 mL in total.",
                    evidence: [AssistantEvidence(kinds: [.bottleFeed], range: nil, matchCount: 4)]
                ),
                calendar: .current
            )
            AssistantMessageView(
                message: AssistantChatMessage(kind: .error, text: "You appear to be offline."),
                calendar: .current
            )
        }
        .padding()
    }
}
