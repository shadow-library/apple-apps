import ShadowDesignSystem
import SwiftUI

struct VaultContentsSections: View {
  let load: VaultContents.Load

  var body: some View {
    switch load {
    case .loading:
      Section { ProgressView().frame(maxWidth: .infinity) }
    case .failed:
      Section {
        ShadowCallout(
          Text("What this covers couldn’t be counted", tableName: "Data"),
          message: Text("Everything is still included; only the counts are missing.", tableName: "Data"), intent: .warning
        )
        .accessibilityIdentifier(DataAccessibilityID.contentsFailed)
      }
    case .loaded(let contents):
      Section {
        ForEach(VaultContents.Item.allCases, id: \.self) { item in
          LabeledContent {
            Text(contents.count(item), format: .number).foregroundStyle(ShadowColor.textSecondary)
          } label: {
            Text(verbatim: DataCopy.item(item))
          }
          .accessibilityIdentifier(DataAccessibilityID.contentsItem(String(describing: item)))
        }
      } header: {
        Text("What it holds", tableName: "Data").foregroundStyle(ShadowColor.textSecondary)
      }
    }
  }
}
