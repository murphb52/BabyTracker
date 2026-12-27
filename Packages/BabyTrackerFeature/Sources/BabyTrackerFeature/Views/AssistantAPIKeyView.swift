import BabyTrackerDomain
import SwiftUI

/// Adds or removes one provider's API key.
struct AssistantAPIKeyView: View {
    @State private var viewModel: AssistantAPIKeyViewModel

    init(setup: AssistantSetup, provider: AssistantProvider) {
        _viewModel = State(initialValue: AssistantAPIKeyViewModel(setup: setup, provider: provider))
    }

    var body: some View {
        Form {
            if viewModel.setup.hasAPIKey(for: viewModel.provider) {
                savedKeySections
            } else {
                keyEntrySection
            }
        }
        .navigationTitle(AssistantProviderText.name(viewModel.provider))
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $viewModel.showsConsent) {
            AssistantConsentView(
                provider: viewModel.provider,
                includesNotes: viewModel.setup.includesNotes,
                accept: viewModel.acceptConsent,
                decline: { viewModel.showsConsent = false }
            )
        }
    }

    private var keyEntrySection: some View {
        Section {
            SecureField("\(AssistantProviderText.name(viewModel.provider)) API key", text: $viewModel.keyDraft)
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

            errorText
        } footer: {
            VStack(alignment: .leading, spacing: 8) {
                Text(AssistantProviderText.billingNote(viewModel.provider))
                Text("The key is kept in this device's Keychain.")
                Link(
                    AssistantProviderText.keyPageTitle(viewModel.provider),
                    destination: AssistantProviderText.keyPage(viewModel.provider)
                )
            }
        }
    }

    @ViewBuilder
    private var savedKeySections: some View {
        if !viewModel.setup.hasConsent(for: viewModel.provider) {
            Section {
                Button("Review What Is Shared") { viewModel.showsConsent = true }
            } footer: {
                Text("Nothing is sent until you allow it.")
            }
        }

        Section {
            Button("Remove API Key", role: .destructive, action: viewModel.removeKey)
                .accessibilityIdentifier("assistant-remove-key-button")

            errorText
        } footer: {
            Text("A key is saved on this device.")
        }
    }

    @ViewBuilder
    private var errorText: some View {
        if let message = viewModel.errorMessage {
            Text(message)
                .foregroundStyle(.red)
        }
    }
}

#Preview("No key") {
    NavigationStack {
        AssistantAPIKeyView(setup: .preview(), provider: .openAI)
    }
}

#Preview("Key saved") {
    NavigationStack {
        AssistantAPIKeyView(setup: .preview(isReady: true), provider: .claude)
    }
}

#Preview("Not yet allowed") {
    NavigationStack {
        AssistantAPIKeyView(setup: .preview(keys: [.openAI], consented: []), provider: .openAI)
    }
}
