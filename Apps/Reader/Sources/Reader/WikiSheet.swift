import ReaderCore
import ShadowDesignSystem
import SwiftUI

struct WikiSheet: View {
  let model: ReaderModel
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    ScrollView {
      if let listing = model.listing, let place = model.wikiPlace {
        NovelWikiView(listing: listing, place: place, content: model.context.content)
          .padding(Spacing.space4)
          .frame(maxWidth: ShadowMetrics.readableWidth)
          .frame(maxWidth: .infinity)
      }
    }
    .shadowSheetHeader(
      Text("Wiki", tableName: "Reader"), contentInsets: .none,
      cancel: ShadowSheetCancel(Text("Done", tableName: "Reader"), identifier: ReaderAccessibilityID.wikiDone) { dismiss() }
    )
    .presentationDetents([.medium, .large])
    #if os(macOS)
      .frame(minWidth: 480, minHeight: 520)
    #endif
  }
}
