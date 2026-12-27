import BabyTrackerDomain
import SwiftUI

public struct AssistantSettingsView: View {
    private let setup: AssistantSetup
    @State private var showsConsent = false

    public init(setup: AssistantSetup) {
        self.setup = setup
    }

    public var body: some View {
        Form {
            apiKeysSection

            if setup.providersWithKey.count > 1 {
                providerSection
            }

            if setup.hasAPIKey {
                useSection
            }

            modelSection

            if setup.hasAPIKey {
                notesSection
            }
        }
        .navigationTitle("Assistant")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showsConsent) {
            AssistantConsentView(
                provider: setup.provider,
                includesNotes: setup.includesNotes,
                accept: {
                    setup.acceptConsent(for: setup.provider)
                    showsConsent = false
                },
                decline: { showsConsent = false }
            )
        }
    }

    private var apiKeysSection: some View {
        Section {
            ForEach(AssistantProvider.allCases, id: \.self) { provider in
                NavigationLink {
                    AssistantAPIKeyView(setup: setup, provider: provider)
                } label: {
                    LabeledContent(
                        AssistantProviderText.name(provider),
                        value: setup.hasAPIKey(for: provider) ? "Added" : "Not added"
                    )
                }
                .accessibilityIdentifier("assistant-key-row-\(provider.rawValue)")
            }
        } header: {
            Text("API Keys")
        } footer: {
            Text("Ask questions about your data with your own Claude or OpenAI API key.")
        }
    }

    private var providerSection: some View {
        Section {
            Picker("Provider", selection: Binding(
                get: { setup.provider },
                set: { provider in
                    setup.setProvider(provider)
                    showsConsent = !setup.hasConsent
                }
            )) {
                ForEach(AssistantProvider.allCases, id: \.self) { provider in
                    Text(AssistantProviderText.name(provider)).tag(provider)
                }
            }
        } header: {
            Text("Answer With")
        } footer: {
            Text("Changing this starts a new chat.")
        }
    }

    @ViewBuilder
    private var useSection: some View {
        if setup.hasConsent {
            Section {
                Toggle("Use Assistant", isOn: Binding(
                    get: { setup.isEnabled },
                    set: setup.setEnabled
                ))
            } footer: {
                Text("Ask from the button at the top of the Summary tab.")
            }
        } else {
            Section {
                Button("Review What Is Shared") { showsConsent = true }
            } footer: {
                Text("Nothing is sent until you allow it.")
            }
        }
    }

    private var modelSection: some View {
        Section {
            Picker("Model", selection: Binding(
                get: { setup.modelChoice },
                set: setup.setModelChoice
            )) {
                Text("Most capable").tag(AssistantModelChoice.mostCapable)
                Text("Balanced").tag(AssistantModelChoice.balanced)
                Text("Fastest and cheapest").tag(AssistantModelChoice.fastest)
            }
        } footer: {
            Text("More capable models cost more for each question.")
        }
    }

    private var notesSection: some View {
        Section {
            Toggle("Include Notes", isOn: Binding(
                get: { setup.includesNotes },
                set: setup.setIncludesNotes
            ))
        } footer: {
            Text("Notes can help with questions like which food came before a rash, but may contain names.")
        }
    }
}

#Preview("No keys") {
    NavigationStack {
        AssistantSettingsView(setup: .preview())
    }
}

#Preview("One key") {
    NavigationStack {
        AssistantSettingsView(setup: .preview(isReady: true))
    }
}

#Preview("Both keys") {
    NavigationStack {
        AssistantSettingsView(setup: .preview(keys: [.claude, .openAI], consented: [.claude, .openAI]))
    }
}

#Preview("Not yet allowed") {
    NavigationStack {
        AssistantSettingsView(setup: .preview(keys: [.claude, .openAI], consented: []))
    }
}
