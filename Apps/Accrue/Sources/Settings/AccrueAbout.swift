import Foundation
import ShadowAppShell

extension AboutDisclosure {
  static var accrue: [AboutDisclosure] {
    [
      .modelProvider(app: .accrue),
      AboutDisclosure(
        id: "receipts", systemImage: "doc.text.viewfinder",
        text: LocalizedStringResource("The text of a receipt goes to your AI provider only after you allow it; the photo stays in your vault.", table: "Settings")),
      .sync(app: .accrue),
      .keychain(app: .accrue),
      .nothingElse(app: .accrue),
    ]
  }
}
