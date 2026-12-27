import ShadowDesignSystem
import SwiftUI

extension View {
  /// Says how a deletion ended: on the Mac in the settings, where it was asked for, and on an iPad in every window, since each of them begins again and none is left of the
  /// screen that asked. OK in one of them is enough.
  func deletionNotice(_ deletion: WorkspaceDeletion) -> some View { modifier(DeletionNotice(deletion: deletion)) }
}

private struct DeletionNotice: ViewModifier {
  let deletion: WorkspaceDeletion

  func body(content: Content) -> some View {
    content.shadowAlert(
      deletion.notice?.title ?? Text(verbatim: ""), isPresented: Binding(get: { deletion.notice != nil }, set: { if !$0 { deletion.notice = nil } }), presenting: deletion.notice
    ) { _ in
      Button(role: .cancel) {
      } label: {
        Text("OK", tableName: "Settings")
      }
      .accessibilityIdentifier(SettingsAccessibilityID.deleteNoticeOK)
    } message: { notice in
      notice.message
    }
  }
}

extension WorkspaceDeletion.Notice {
  var title: Text {
    switch self {
    case .deleted, .leftovers: Text("Your workspace was deleted", tableName: "Settings")
    case .kept: Text("Your workspace was not deleted", tableName: "Settings")
    }
  }

  var message: Text {
    switch self {
    case .deleted: Text("Nothing of it is left on this device. You can begin again now.", tableName: "Settings")
    case .leftovers:
      Text("You can begin again now. Some of its files could not be removed yet, and go when you next open Shadow Folio.", tableName: "Settings")
    case .kept(wasSyncing: false):
      Text("Its files could not be moved, so everything is still here. Restart the app and delete again.", tableName: "Settings")
    case .kept(wasSyncing: true):
      Text(
        "Its files could not be moved, so everything is still here. Sync is off now. Turn it on again in the settings, or restart the app and delete again.", tableName: "Settings")
    }
  }
}
