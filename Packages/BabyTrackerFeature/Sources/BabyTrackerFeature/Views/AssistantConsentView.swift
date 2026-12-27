import SwiftUI

/// Shown before anything is sent to Anthropic.
public struct AssistantConsentView: View {
    let includesNotes: Bool
    let accept: () -> Void
    let decline: () -> Void

    public init(includesNotes: Bool, accept: @escaping () -> Void, decline: @escaping () -> Void) {
        self.includesNotes = includesNotes
        self.accept = accept
        self.decline = decline
    }

    public var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("When you ask a question, the data needed to answer it is sent to Anthropic, the company that makes Claude, using your own API key.")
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
                    Text("This is health information. Anthropic handles it under the terms of your API account, and may keep it for a period.")
                    Link("Anthropic's privacy policy", destination: URL(string: "https://www.anthropic.com/legal/privacy")!)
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

#Preview("Notes included") {
    AssistantConsentView(includesNotes: true, accept: {}, decline: {})
}

#Preview("Notes off") {
    AssistantConsentView(includesNotes: false, accept: {}, decline: {})
}
