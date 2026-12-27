import BabyTrackerDomain
import SwiftUI

public struct AssistantChatView: View {
    @Bindable private var viewModel: AssistantChatViewModel
    @Environment(\.dismiss) private var dismiss

    public init(viewModel: AssistantChatViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    if viewModel.messages.isEmpty {
                        starterQuestions
                    }

                    ForEach(viewModel.messages) { message in
                        AssistantMessageView(message: message, calendar: viewModel.calendar)
                    }

                    if viewModel.isAnswering {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text(viewModel.progressText)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    if viewModel.retryQuestion != nil {
                        Button("Try Again", systemImage: "arrow.clockwise", action: viewModel.retry)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding()
            }
            .defaultScrollAnchor(.bottom, for: .sizeChanges)
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom) { inputBar }
            .navigationTitle("Ask AI")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("New Chat", systemImage: "square.and.pencil", action: viewModel.startNewConversation)
                        .disabled(viewModel.messages.isEmpty)
                }
            }
            .onAppear(perform: viewModel.refreshConversation)
        }
    }

    private var starterQuestions: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Ask about what you've logged.")
                .font(.headline)

            ForEach(viewModel.starterQuestions, id: \.self) { question in
                Button {
                    viewModel.send(question)
                } label: {
                    Text(question)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.bordered)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var inputBar: some View {
        VStack(spacing: 6) {
            HStack(alignment: .bottom, spacing: 8) {
                TextField("Ask a question", text: $viewModel.draft, axis: .vertical)
                    .lineLimit(1...5)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 20))
                    .accessibilityIdentifier("assistant-question-field")

                if viewModel.isAnswering {
                    Button("Stop", systemImage: "stop.circle.fill", action: viewModel.stop)
                        .labelStyle(.iconOnly)
                        .font(.largeTitle)
                } else {
                    Button("Send", systemImage: "arrow.up.circle.fill", action: viewModel.sendDraft)
                        .labelStyle(.iconOnly)
                        .font(.largeTitle)
                        .disabled(!viewModel.canSend)
                        .accessibilityIdentifier("assistant-send-button")
                }
            }

            Text("\(AssistantProviderText.name(viewModel.setup.provider)) can be wrong. This isn't medical advice.")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.bar)
    }
}

#Preview("Empty") {
    AssistantChatView(viewModel: AssistantChatViewModel(
        setup: .preview(isReady: true),
        makeContext: { AssistantPreviewContext.make() }
    ))
}

#Preview("Answered") {
    AssistantChatView(viewModel: AssistantChatViewModel(
        setup: .preview(isReady: true),
        messages: [
            AssistantChatMessage(kind: .question, text: "How many bottles today?"),
            AssistantChatMessage(
                kind: .answer,
                text: "4 bottles today, 480 mL in total.",
                evidence: [AssistantEvidence(kinds: [.bottleFeed], range: nil, matchCount: 4)]
            ),
        ],
        makeContext: { AssistantPreviewContext.make() }
    ))
}

#Preview("OpenAI") {
    AssistantChatView(viewModel: AssistantChatViewModel(
        setup: .preview(keys: [.openAI], consented: [.openAI]),
        makeContext: { AssistantPreviewContext.make() }
    ))
}

#Preview("Error") {
    AssistantChatView(viewModel: AssistantChatViewModel(
        setup: .preview(isReady: true),
        messages: [
            AssistantChatMessage(kind: .question, text: "How many bottles today?"),
            AssistantChatMessage(kind: .error, text: "You appear to be offline."),
        ],
        makeContext: { AssistantPreviewContext.make() }
    ))
}
