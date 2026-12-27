import BabyTrackerDomain
import SwiftUI

/// Shown before anything is sent to a provider.
public struct AssistantConsentView: View {
    let provider: AssistantProvider
    let includesNotes: Bool
    let accept: () -> Void
    let decline: () -> Void

    public init(
        provider: AssistantProvider,
        includesNotes: Bool,
        accept: @escaping () -> Void,
        decline: @escaping () -> Void
    ) {
        self.provider = provider
        self.includesNotes = includesNotes
        self.accept = accept
        self.decline = decline
    }

    public var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("When you ask a question, the data needed to answer it is sent to \(AssistantProviderText.recipient(provider)), using your own API key.")
                }

                Section("What is sent") {
                    Label("Your question", systemImage: "text.bubble")
                    Label("Event types, times and amounts", systemImage: "clock")
                    Label("Food and medicine names", systemImage: "pills")
                    Label("Your baby's age", systemImage: "calendar")
                    if includesNotes {
                        Label("Notes on events. You can turn this off.", systemImage: "note.text")
                    }
                }

                Section("What the app never adds") {
                    Label("Your baby's name, birth date or photo", systemImage: "person.slash")
                    Label("Caregiver names", systemImage: "person.2.slash")
                }

                Section {
                    Text("Anything you type, in a question or a note, is sent as written, including names.")
                    Text("This is health information. \(AssistantProviderText.company(provider)) handles it under the terms of your API account, and may keep it for a period.")
                    Link(
                        "\(AssistantProviderText.company(provider))'s privacy policy",
                        destination: AssistantProviderText.privacyPolicy(provider)
                    )
                }
            }
            .navigationTitle("Before you ask")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Not Now", action: decline)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Allow", action: accept)
                        .accessibilityIdentifier("assistant-consent-allow")
                }
            }
        }
    }
}

#Preview("Claude, notes included") {
    AssistantConsentView(provider: .claude, includesNotes: true, accept: {}, decline: {})
}

#Preview("OpenAI, notes off") {
    AssistantConsentView(provider: .openAI, includesNotes: false, accept: {}, decline: {})
}
