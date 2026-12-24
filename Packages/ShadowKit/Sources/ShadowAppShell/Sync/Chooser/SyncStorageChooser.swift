import ShadowCore
import ShadowDesignSystem
import ShadowSyncRuntime
import SwiftUI

/// Asks where the owner's vault is kept: iCloud, OneDrive, Google Drive, other storage or this device only, each with what it means and why it cannot be used where it
/// cannot. It connects the storage itself, through the same steps as Sync Settings, and calls `onFinish` once the choice stands. For an app launched with
/// `attachesICloudOnFirstUse: false`. It scrolls nothing and has no title bar, so it goes into the app's own page; without a runtime that syncs (a demo, a preview, a UI
/// test) only This Device Only can be chosen.
public struct SyncStorageChooser: View {
  @State private var model: SyncStorageChooserModel
  @State private var showsOtherStorage = false
  private let onFinish: (SyncStorageChoice) -> Void

  public init(sync: SyncRuntimes, onFinish: @escaping (SyncStorageChoice) -> Void) {
    _model = State(initialValue: SyncStorageChooserModel(sync: sync))
    self.onFinish = onFinish
  }

  public var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space4) {
      introduction
      if let failure = model.failure { ShadowValidationMessage(failure.text, identifier: ShellAccessibilityID.syncChooserFailure.id) }
      if let kind = model.attached {
        AlreadySyncing(kind: kind)
        if model.isAskingToDisconnect { DisconnectQuestion(model: model, kind: kind) }
        if model.isDisconnecting { WorkingRow(text: Text("Turning sync off once the sync in progress ends…", tableName: "SyncSettings", bundle: .module)) }
      } else if let connect = model.connect, model.isConnecting {
        SyncConnectStep(model: connect).shadowCard()
      } else {
        cards
      }
      actions
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .syncFolderImporter(model.connect)
    .task(id: model.sync.runtime.map(ObjectIdentifier.init)) { await model.refresh() }
    .onChange(of: model.sync.status) { Task { await model.refresh() } }
    .onDisappear { model.leave() }
    .appIdentity(model.sync.identity)
  }

  private var app: AppIdentity { model.sync.identity }

  private var introduction: some View {
    VStack(alignment: .leading, spacing: Spacing.space2) {
      Text("Where to keep your \(app.vaultNoun)", tableName: "SyncSettings", bundle: .module)
        .shadowFont(.title2)
        .foregroundStyle(ShadowColor.textPrimary)
        .accessibilityAddTraits(.isHeader)
      Text(
        "Whatever syncs is end-to-end encrypted before it leaves this device, so the company that runs the storage cannot read it. You can change your choice later in Settings.",
        tableName: "SyncSettings", bundle: .module
      )
      .foregroundStyle(ShadowColor.textSecondary)
      .fixedSize(horizontal: false, vertical: true)
    }
  }

  @ViewBuilder
  private var cards: some View {
    let options = model.options
    ForEach(options.filter { !Self.isOther($0.kind) }) { card($0) }
    Button {
      showsOtherStorage.toggle()
    } label: {
      HStack(spacing: Spacing.space2) {
        Text("Other storage", tableName: "SyncSettings", bundle: .module)
        Image(systemName: "chevron.forward")
          .rotationEffect(.degrees(showsOtherStorage ? 90 : 0))
          .accessibilityHidden(true)
      }
      .foregroundStyle(ShadowColor.accentText)
      .frame(minHeight: ShadowMetrics.tapTarget)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityValue(showsOtherStorage ? Text("Expanded", tableName: "SyncSettings", bundle: .module) : Text("Collapsed", tableName: "SyncSettings", bundle: .module))
    .shellID(.syncChooserOtherStorage)
    if showsOtherStorage { ForEach(options.filter { Self.isOther($0.kind) }) { card($0) } }
    StorageCard(
      title: Text("This Device Only", tableName: "SyncSettings", bundle: .module), systemImage: StorageCard.thisDeviceImage,
      message: Text("Your \(app.vaultNoun) does not sync. It stays here and in this device’s own backups.", tableName: "SyncSettings", bundle: .module),
      isEnabled: true, isSelected: model.selection == .thisDevice, identifier: ShellAccessibilityID.syncChooserThisDevice.id
    ) { model.select(.thisDevice) }
    if model.readiness == .starting {
      WorkingRow(text: Text("Getting sync ready…", tableName: "SyncSettings", bundle: .module))
    }
  }

  private func card(_ option: SyncProviderOption) -> some View {
    StorageCard(
      title: Text(verbatim: option.name), systemImage: option.systemImage, message: Text(verbatim: model.refusal(of: option) ?? option.choice),
      isEnabled: model.isEnabled(option), isSelected: model.selection == .storage(option.kind),
      identifier: ShellAccessibilityID.syncChooserStorage.row(option.kind.rawValue)
    ) { model.select(.storage(option.kind)) }
  }

  private static func isOther(_ kind: SyncProviderKind) -> Bool {
    switch kind {
    case .localFolder, .s3: true
    case .iCloud, .oneDrive, .googleDrive: false
    }
  }

  @ViewBuilder
  private var actions: some View {
    if let connect = model.connect, model.isConnecting, model.attached == nil {
      SyncActionRow {
        if connect.step.goesBack || connect.step == .working(.checking) {
          Button {
            connect.back()
          } label: {
            Text("Back", tableName: "SyncSettings", bundle: .module)
          }
          .buttonStyle(.shadowBordered)
          .shellID(.syncChooserBack)
        }
        if connect.step.isFinished { continueButton { await model.finish() } }
      }
    } else {
      SyncActionRow {
        if model.attached != nil, !model.isAskingToDisconnect {
          Button {
            model.isAskingToDisconnect = true
          } label: {
            Text("Use Another Storage…", tableName: "SyncSettings", bundle: .module)
          }
          .buttonStyle(.shadowBordered)
          .disabled(!model.canDisconnect)
          .shellID(.syncChooserChange)
        }
        continueButton { await model.proceed() }.disabled(!model.canContinue)
      }
    }
  }

  private func continueButton(_ action: @escaping () async -> SyncStorageChoice?) -> some View {
    Button {
      Task { if let choice = await action() { onFinish(choice) } }
    } label: {
      Text("Continue", tableName: "SyncSettings", bundle: .module)
    }
    .buttonStyle(.shadowFilled)
    .shellID(.syncChooserContinue)
  }
}

extension SyncProviderOption {
  /// What choosing this storage first means, where `summary` says only what it is.
  fileprivate var choice: String {
    switch kind {
    case .iCloud: String(localized: "Syncs with your other devices through your iCloud account. There is nothing to sign in to here.", table: "SyncSettings", bundle: .module)
    case .oneDrive: String(localized: "Syncs through the app’s own folder in your OneDrive. You sign in once on each device.", table: "SyncSettings", bundle: .module)
    case .googleDrive:
      String(localized: "Syncs through the app’s hidden folder in your Google Drive. You sign in once on each device.", table: "SyncSettings", bundle: .module)
    case .localFolder, .s3: summary
    }
  }
}

struct StorageCard: View {
  static let thisDeviceImage = "internaldrive"

  let title: Text
  let systemImage: String
  let message: Text
  let isEnabled: Bool
  let isSelected: Bool
  let identifier: String
  let select: () -> Void

  var body: some View {
    Button(action: select) {
      HStack(alignment: .top, spacing: Spacing.space3) {
        Image(systemName: systemImage)
          .shadowFont(.title3)
          .foregroundStyle(isEnabled ? ShadowColor.accentText : ShadowColor.textTertiary)
          .frame(width: ShadowMetrics.tapTarget)
          .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: Spacing.space1) {
          title.shadowFont(.headline).foregroundStyle(isEnabled ? ShadowColor.textPrimary : ShadowColor.textSecondary)
          message.shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary).fixedSize(horizontal: false, vertical: true)
        }
        Spacer(minLength: 0)
        if isEnabled {
          Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
            .foregroundStyle(isSelected ? ShadowColor.accentText : ShadowColor.textTertiary)
            .accessibilityHidden(true)
        }
      }
      .padding(Spacing.space4)
      .frame(maxWidth: .infinity, alignment: .leading)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .shadowCard()
    .disabled(!isEnabled)
    .accessibilityAddTraits(isSelected ? .isSelected : [])
    .accessibilityIdentifier(identifier)
  }
}

private struct AlreadySyncing: View {
  @Environment(\.appIdentity) private var app
  let kind: SyncProviderKind

  var body: some View {
    ShadowCallout(
      Text("Your \(app.vaultNoun) already syncs with \(SyncProviderOption.name(of: kind)).", tableName: "SyncSettings", bundle: .module), intent: .success,
      systemImage: "checkmark.circle", identifier: ShellAccessibilityID.syncChooserConnected.id
    ) { EmptyView() }
  }
}

private struct DisconnectQuestion: View {
  @Environment(\.appIdentity) private var app
  let model: SyncStorageChooserModel
  let kind: SyncProviderKind

  var body: some View {
    ShadowCallout(
      Text("Stop syncing with \(SyncProviderOption.name(of: kind))?", tableName: "SyncSettings", bundle: .module),
      message: Text(
        "Nothing is deleted: your \(app.vaultNoun) stays on this device, and what \(SyncProviderOption.name(of: kind)) holds already stays there. Then choose again where to keep it.",
        tableName: "SyncSettings", bundle: .module), intent: .warning, systemImage: "questionmark.circle", identifier: ShellAccessibilityID.syncChooserChangeNotice.id
    ) {
      Button {
        model.isAskingToDisconnect = false
      } label: {
        Text("Cancel", tableName: "SyncSettings", bundle: .module)
      }
      .shellID(.syncChooserChangeCancel)
      Button(role: .destructive) {
        Task { await model.disconnect() }
      } label: {
        Text("Disconnect", tableName: "SyncSettings", bundle: .module)
      }
      .shellID(.syncChooserChangeConfirm)
    }
  }
}

#Preview {
  ScrollView {
    SyncStorageChooser(
      sync: SyncRuntimes(
        identity: AppIdentity(id: "com.shadow.apps.preview", displayName: "Preview", vaultNoun: "workspace", vaultTitle: "Workspace", exampleBucketName: "my-workspace"),
        factory: nil)
    ) { _ in }
    .padding(Spacing.space4)
  }
}
