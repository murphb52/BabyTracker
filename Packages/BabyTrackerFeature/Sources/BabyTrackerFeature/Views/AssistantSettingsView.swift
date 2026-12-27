import BabyTrackerDomain
import SwiftUI

public struct AssistantSettingsView: View {
    @State private var viewModel: AssistantSettingsViewModel

    public init(setup: AssistantSetup) {
        _viewModel = State(initialValue: AssistantSettingsViewModel(setup: setup))
    }

    public var body: some View {
        Form {
            if viewModel.setup.hasAPIKey {
                optionsSections
            } else {
                keyEntrySection
            }
        }
        .navigationTitle("Assistant")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $viewModel.showsConsent) {
            AssistantConsentView(
                includesNotes: viewModel.setup.includesNotes,
                accept: viewModel.acceptConsent,
                decline: { viewModel.showsConsent = false }
            )
        }
    }

    private var keyEntrySection: some View {
        Section {
            SecureField("Claude API key", text: $viewModel.keyDraft)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .accessibilityIdentifier("assistant-api-key-field")

            Button {
                Task { await viewModel.saveKey() }
            } label: {
                if viewModel.isCheckingKey {
                    ProgressView()
                } else {
                    Text("Check and Save")
                }
            }
            .disabled(!viewModel.canSaveKey)
            .accessibilityIdentifier("assistant-save-key-button")

            if let message = viewModel.errorMessage {
                Text(message)
                    .foregroundStyle(.red)
            }
        } header: {
            Text("Ask questions about your data")
        } footer: {
            VStack(alignment: .leading, spacing: 8) {
                Text("Use your own Claude API key. Each question is billed to your API account, which is separate from a Claude Pro or Max subscription.")
                Text("The key is kept in this device's Keychain.")
                Link("Get a key from the Claude Console", destination: URL(string: "https://platform.claude.com/settings/keys")!)
            }
        }
    }

    @ViewBuilder
    private var optionsSections: some View {
        if viewModel.setup.hasConsent {
            Section {
                Toggle("Use Assistant", isOn: Binding(
                    get: { viewModel.setup.isEnabled },
                    set: viewModel.setup.setEnabled
                ))
            } footer: {
                Text("Ask from the button at the top of the Summary tab.")
            }
        } else {
            Section {
                Button("Review What Is Shared") { viewModel.showsConsent = true }
            } footer: {
                Text("Nothing is sent until you allow it.")
            }
        }

        Section {
            Picker("Model", selection: Binding(
                get: { viewModel.setup.modelChoice },
                set: viewModel.setup.setModelChoice
            )) {
                Text("Most capable").tag(AssistantModelChoice.mostCapable)
                Text("Balanced").tag(AssistantModelChoice.balanced)
                Text("Fastest and cheapest").tag(AssistantModelChoice.fastest)
            }
        } footer: {
            Text("More capable models cost more for each question.")
        }

        Section {
            Toggle("Include Notes", isOn: Binding(
                get: { viewModel.setup.includesNotes },
                set: viewModel.setup.setIncludesNotes
            ))
        } footer: {
            Text("Notes can help with questions like which food came before a rash, but may contain names.")
        }

        Section {
            Button("Remove API Key", role: .destructive, action: viewModel.removeKey)
                .accessibilityIdentifier("assistant-remove-key-button")

            if let message = viewModel.errorMessage {
                Text(message)
                    .foregroundStyle(.red)
            }
        }
    }
}

#Preview("Not set up") {
    NavigationStack {
        AssistantSettingsView(setup: .preview())
    }
}

#Preview("Set up") {
    NavigationStack {
        AssistantSettingsView(setup: .preview(isReady: true))
    }
}
