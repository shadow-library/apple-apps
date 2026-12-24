import ShadowAI
import ShadowCore
import ShadowDesignSystem
import SwiftUI

struct KeyEntryForm: View {
  let model: AISettingsModel
  let provider: ModelProviderKind

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space3) {
      ShadowPasswordField(
        text: draft, label: Text("API key", tableName: "AISettings", bundle: .module), prompt: keyPrompt,
        showLabel: Text("Show Key", tableName: "AISettings", bundle: .module), hideLabel: Text("Hide Key", tableName: "AISettings", bundle: .module),
        identifier: ShellAccessibilityID.aiKeyField.row(provider.rawValue), revealIdentifier: ShellAccessibilityID.aiKeyReveal.row(provider.rawValue)
      )
      .disabled(model.entry(provider) == .checking)
      .onSubmit { Task { await model.submitKey(for: provider) } }
      feedback
      HStack {
        if model.entry(provider) == .checking { ProgressView().controlSize(.small) }
        Spacer(minLength: Spacing.space3)
        Button {
          Task { await model.submitKey(for: provider) }
        } label: {
          Text("Check and Save", tableName: "AISettings", bundle: .module)
        }
        .buttonStyle(.shadowBordered)
        .disabled(!model.canSubmitKey(provider))
        .shellID(.aiKeySave, row: provider.rawValue)
      }
    }
  }

  private var keyPrompt: Text {
    model.storedKeys.contains(provider)
      ? Text("Paste a new key to replace it", tableName: "AISettings", bundle: .module) : Text("Paste your key", tableName: "AISettings", bundle: .module)
  }

  private var draft: Binding<String> {
    Binding(
      get: { model.keyDrafts[provider] ?? "" },
      set: {
        model.keyDrafts[provider] = $0
        model.keyDraftChanged(provider)
      })
  }

  @ViewBuilder
  private var feedback: some View {
    switch model.entry(provider) {
    case .idle:
      if let unreadable = model.unreadableKeys[provider] {
        ShadowCallout(
          unreadable.text, intent: .warning, systemImage: "lock", identifier: ShellAccessibilityID.aiKeyUnreadable.row(provider.rawValue)
        ) { EmptyView() }
      }
    case .checking: EmptyView()
    case .rejected(let error), .failed(let error): ShadowValidationMessage(error.text, identifier: ShellAccessibilityID.aiKeyFailure.row(provider.rawValue))
    case .unverified(let error):
      ShadowCallout(
        Text("The key could not be checked.", tableName: "AISettings", bundle: .module), message: error.text, intent: .warning, systemImage: "exclamationmark.triangle",
        identifier: ShellAccessibilityID.aiKeyUnverified.row(provider.rawValue)
      ) {
        Button {
          Task { await model.saveUnverified(for: provider) }
        } label: {
          Text("Save Anyway", tableName: "AISettings", bundle: .module)
        }
        .shellID(.aiKeySaveAnyway, row: provider.rawValue)
      }
    }
  }
}
