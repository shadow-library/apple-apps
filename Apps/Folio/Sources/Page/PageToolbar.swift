import FolioCore
import ShadowDesignSystem
import SwiftUI

/// The page's buttons, and on iOS its title once the large one was scrolled away.
struct PageToolbar: ToolbarContent {
  let model: PageModel
  let contents: PageContents
  let isCompact: Bool
  let isEmbedded: Bool
  @Binding var isOutlineShown: Bool
  @Binding var isInfoShown: Bool

  private var header: PageHeader { contents.header }

  var body: some ToolbarContent {
    #if !os(macOS)
      if !isEmbedded {
        ToolbarItem(placement: .principal) {
          Text(verbatim: PageTitle.shown(model.title.text))
            .shadowFont(.headline)
            .lineLimit(1)
            .opacity(model.isTitleAway ? 1 : 0)
            .shadowAnimation(.fast, value: model.isTitleAway)
            .accessibilityHidden(!model.isTitleAway)
        }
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
      PageOptionsMenu(
        model: model, contents: contents, isEmbedded: isEmbedded, showOutline: isCompact || isEmbedded ? { isOutlineShown = true } : nil, showInfo: { isInfoShown = true }
      )
      .popover(isPresented: $isInfoShown) { PageInfo(model: model, contents: contents) }
      .shadowBarItem()
    }
    // Beside the text it opens; an iPhone and a template's screen have it in the menu.
    if !isCompact, !isEmbedded, header.page.variant == .page {
      ToolbarItem(placement: .primaryAction) {
        Button {
          isOutlineShown.toggle()
        } label: {
          Label {
            Text("Outline", tableName: "Page")
          } icon: {
            Image(systemName: "sidebar.trailing")
          }
        }
        .keyboardShortcut("i", modifiers: [.command, .option])
        .help(Text("Outline", tableName: "Page"))
        .shadowBarItem()
        .accessibilityAddTraits(isOutlineShown ? .isSelected : [])
        .accessibilityIdentifier(PageAccessibilityID.outlineToggle)
      }
    }
  }
}
