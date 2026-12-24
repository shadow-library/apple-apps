import ShadowDesignSystem
import SwiftUI

/// The names of what could not be taken along, folded in while there are many. Shown as rows of a list or form.
struct LeftOutNames: View {
  private static let shownAtOnce = 5

  let title: Text
  let names: [String]
  let identifier: String
  @State private var isOpen: Bool

  init(_ title: Text, names: [String], identifier: String) {
    self.title = title
    self.names = names
    self.identifier = identifier
    _isOpen = State(initialValue: names.count <= Self.shownAtOnce)
  }

  var body: some View {
    DisclosureGroup(isExpanded: $isOpen) {
      ForEach(Array(names.enumerated()), id: \.offset) { _, name in
        Group {
          if name.isEmpty { Text("A file without a name", tableName: "Transfer") } else { Text(verbatim: name) }
        }
        .shadowFont(.footnote)
        .foregroundStyle(ShadowColor.textSecondary)
        .textSelection(.enabled)
      }
    } label: {
      Label(title: { title }, icon: { Image(systemName: "paperclip") }).shadowFont(.subheadline)
    }
    .accessibilityIdentifier(identifier)
  }
}
