import Observation
import ShadowAI
import ShadowCore
import ShadowDesignSystem
import ShadowStore
import SwiftUI

@MainActor
@Observable
final class ConsentPromptModel {
  let request: AIConsentRequest
  let disclosure: ConsentDisclosure?
  private(set) var isBusy = false
  private(set) var failure: PresentedError?
  private let services: AIServices
  private let store: VaultStore

  init(request: AIConsentRequest, services: AIServices, store: VaultStore) {
    self.request = request
    self.services = services
    self.store = store
    disclosure = ConsentDisclosure(request, among: services.disclosures)
  }

  var appName: String { services.identity.displayName }

  var canAllow: Bool { disclosure != nil && !isBusy }

  func allow() async -> Bool {
    guard canAllow else { return false }
    isBusy = true
    defer { isBusy = false }
    do {
      try await services.grant(request, in: store)
      failure = nil
      return true
    } catch {
      failure = AIErrors.presented(error, app: services.identity)
      return false
    }
  }
}

struct ConsentSheet: View {
  @State private var model: ConsentPromptModel
  let onAllowed: () -> Void
  let onDeclined: () -> Void

  init(request: AIConsentRequest, services: AIServices, store: VaultStore, onAllowed: @escaping () -> Void, onDeclined: @escaping () -> Void) {
    _model = State(initialValue: ConsentPromptModel(request: request, services: services, store: store))
    self.onAllowed = onAllowed
    self.onDeclined = onDeclined
  }

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space4) {
      title.shadowFont(.title3).foregroundStyle(ShadowColor.textPrimary).accessibilityAddTraits(.isHeader)
      details
      answers
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(Spacing.space4)
    .shadowFittedDetents()
    .shadowSheetStyle(.form)
    .interactiveDismissDisabled(model.isBusy)
  }

  private var title: Text {
    model.request.provider == .demo
      ? Text("Let the demo use this?", tableName: "AISettings", bundle: .module)
      : Text("Send this to \(model.request.provider.displayName)?", tableName: "AISettings", bundle: .module)
  }

  private var details: some View {
    VStack(alignment: .leading, spacing: Spacing.space4) {
      if let failure = model.failure { ShadowValidationMessage(failure.text, identifier: ShellAccessibilityID.consentFailure.id) }
      destination
      explanation
      Text("You can revoke this at any time in AI settings.", tableName: "AISettings", bundle: .module).shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary)
    }
    .accessibilityElement(children: .contain)
    .shellID(.consentContent)
  }

  private var answers: some View {
    ShadowButtonRow(spacing: Spacing.space3, fillsWidth: true) {
      Button(action: onDeclined) {
        Text("Don’t Allow", tableName: "AISettings", bundle: .module).frame(maxWidth: .infinity)
      }
      .buttonStyle(.shadowBordered)
      .disabled(model.isBusy)
      .keyboardShortcut(.cancelAction)
      .shellID(.consentDeny)
      Button {
        Task {
          if await model.allow() { onAllowed() }
        }
      } label: {
        Text("Allow", tableName: "AISettings", bundle: .module).frame(maxWidth: .infinity)
      }
      .buttonStyle(.shadowFilled)
      .disabled(!model.canAllow)
      .keyboardShortcut(.defaultAction)
      .shellID(.consentAllow)
    }
  }

  private var destination: some View {
    VStack(alignment: .leading, spacing: Spacing.space1) {
      Text(verbatim: model.request.provider.displayName).shadowFont(.headline)
      if model.request.provider == .demo {
        Text("Answered on this device. Nothing is sent.", tableName: "AISettings", bundle: .module).shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary)
      } else {
        Text(verbatim: model.request.host).shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary).textSelection(.enabled)
      }
    }
  }

  @ViewBuilder
  private var explanation: some View {
    if let disclosure = model.disclosure {
      VStack(alignment: .leading, spacing: Spacing.space2) {
        Text(verbatim: disclosure.title).shadowFont(.subheadline)
        Text(verbatim: disclosure.explanation(provider: model.request.provider.displayName))
      }
    } else {
      ShadowCallout(
        Text("This request needs a newer version of \(model.appName).", tableName: "AISettings", bundle: .module),
        message: Text("It describes data this version cannot explain, so nothing can be allowed here.", tableName: "AISettings", bundle: .module), intent: .warning,
        systemImage: "exclamationmark.triangle", identifier: ShellAccessibilityID.consentUnsupportedNotice.id
      ) { EmptyView() }
    }
  }
}

extension View {
  public func aiConsentSheet(_ request: Binding<AIConsentRequest?>, services: AIServices, store: VaultStore, onAllowed: @escaping () -> Void) -> some View {
    sheet(isPresented: Binding(get: { request.wrappedValue != nil }, set: { if !$0 { request.wrappedValue = nil } })) {
      if let pending = request.wrappedValue {
        ConsentSheet(
          request: pending, services: services, store: store,
          onAllowed: {
            request.wrappedValue = nil
            onAllowed()
          },
          onDeclined: { request.wrappedValue = nil })
      }
    }
  }
}
