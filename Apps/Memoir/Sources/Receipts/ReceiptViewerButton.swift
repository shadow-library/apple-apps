import Foundation
import MemoirCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

struct ReceiptViewerButton: View {
  let receipt: UUID
  let subject: String
  let context: MemoirScreenContext
  @State private var isViewing = false
  @Environment(SyncRuntimes.self) private var sync: SyncRuntimes?

  var body: some View {
    Button {
      isViewing = true
    } label: {
      Label(title: { Text("View Receipt", tableName: "Receipts") }, icon: { Image(systemName: "doc.text.image") })
    }
    .buttonStyle(.bordered)
    .accessibilityIdentifier(ReceiptsAccessibilityID.viewerOpen)
    .sheet(isPresented: $isViewing) {
      let main = context.stores.main
      ReceiptViewer(model: ReceiptViewerModel(receiptID: receipt, main: main, blobs: .live(main: main, sync: sync)), subject: subject)
        .shadowSheetStyle(.full)
    }
  }

  static var deletionNote: String { String(localized: "Its receipt photo is deleted too.", table: "Receipts") }
}
