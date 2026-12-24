import FolioCore
import ShadowDesignSystem
import SwiftUI

/// The page's buttons, and on iOS its title once the large one was scrolled away.
struct PageToolbar: ToolbarContent {
  let model: PageModel
  let contents: PageContents
  @Binding var isOutlineShown: Bool
  @Binding var isInfoShown: Bool

  private var header: PageHeader { contents.header }

  var body: some ToolbarContent {
    #if !os(macOS)
      ToolbarItem(placement: .principal) {
        Text(verbatim: PageTitle.shown(model.title.text))
          .shadowFont(.headline)
          .lineLimit(1)
          .opacity(model.isTitleAway ? 1 : 0)
          .shadowAnimation(.fast, value: model.isTitleAway)
          .accessibilityHidden(!model.isTitleAway)
      }
    #endif
    if header.standing == .live {
      ToolbarItem(placement: .primaryAction) {
        Button {
          model.setFavorite(!header.isFavorite)
        } label: {
          Label {
            header.isFavorite ? Text("Remove from Favorites", tableName: "Page") : Text("Add to Favorites", tableName: "Page")
          } icon: {
            Image(systemName: header.isFavorite ? "star.fill" : "star")
          }
        }
        .help(header.isFavorite ? Text("Remove from Favorites", tableName: "Page") : Text("Add to Favorites", tableName: "Page"))
        .shadowBarItem()
        .accessibilityIdentifier(PageAccessibilityID.favorite)
      }
    }
    ToolbarItem(placement: .primaryAction) {
      PageOptionsMenu(model: model, contents: contents, showOutline: model.editor == nil ? nil : { isOutlineShown.toggle() }, showInfo: { isInfoShown = true })
        .popover(isPresented: $isInfoShown) { PageInfo(model: model, contents: contents) }
        .shadowBarItem()
    }
  }
}
