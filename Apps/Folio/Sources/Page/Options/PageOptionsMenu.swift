import FolioCore
import ShadowDesignSystem
import SwiftUI

/// Everything about the page on screen, in the toolbar: how it looks first, then what can be done with it.
struct PageOptionsMenu: View {
  let model: PageModel
  let contents: PageContents
  /// A template's screen has a menu of its own beside this one.
  let isEmbedded: Bool
  let showOutline: (() -> Void)?
  let showInfo: () -> Void

  private var header: PageHeader { contents.header }
  private var layout: PageLayout { header.page.layout }
  private var isPage: Bool { header.page.variant == .page }

  var body: some View {
    Menu {
      Group {
        #if !os(macOS)
          if header.isEditable || header.page.variant == .database && !header.standing.isTrashed { history }
        #endif
        if isPage { looks }
        if header.isEditable { decorations }
        Section {
          if isPage {
            item(Text("Find in Page…", tableName: "Page"), "magnifyingglass", PageAccessibilityID.optionsFind) { model.showFind() }
            if let showOutline { item(Text("Outline", tableName: "Page"), "list.bullet.indent", PageAccessibilityID.optionsOutline, showOutline) }
          }
          item(Text("Page Info", tableName: "Page"), "info.circle", PageAccessibilityID.optionsInfo, showInfo)
          item(Text("Copy Link", tableName: "Page"), "link", PageAccessibilityID.optionsCopyLink) { model.copyLink() }
          if isPage { item(Text("Copy Page", tableName: "Page"), "doc.on.doc", PageAccessibilityID.optionsCopyPage) { model.copyPage() } }
        }
        // What is in the trash is restored or deleted from its banner, and a template's page is no page of the workspace.
        if header.standing == .live { PageActionsMenu(page: model.page) }
      }
      .shadowMenuContent()
    } label: {
      Label {
        isEmbedded ? Text("Page Style", tableName: "Page") : Text("More Options", tableName: "Page")
      } icon: {
        Image(systemName: isEmbedded ? "textformat" : "ellipsis")
      }
    }
    .menuIndicator(.hidden)
    .accessibilityIdentifier(PageAccessibilityID.options)
  }

  /// The rows of a locked database can still change, so that it keeps both.
  private var history: some View {
    let steps = model.window.steps
    return ControlGroup {
      item(Text("Undo", tableName: "Page"), "arrow.uturn.backward", PageAccessibilityID.optionsUndo) { steps.undo() }.disabled(steps.next.undo == nil)
      item(Text("Redo", tableName: "Page"), "arrow.uturn.forward", PageAccessibilityID.optionsRedo) { steps.redo() }.disabled(steps.next.redo == nil)
    }
  }

  private var looks: some View {
    Section {
      Menu {
        if layout.hasUnknownFont { NewerMenuChoice() }
        font(.sans, Text("Sans Serif", tableName: "Page"), PageAccessibilityID.optionsFontSans)
        font(.serif, Text("Serif", tableName: "Page"), PageAccessibilityID.optionsFontSerif)
        font(.mono, Text("Monospaced", tableName: "Page"), PageAccessibilityID.optionsFontMono)
      } label: {
        Label {
          Text("Font", tableName: "Page")
        } icon: {
          Image(systemName: "textformat")
        }
      }
      .accessibilityIdentifier(PageAccessibilityID.optionsFont)
      Toggle(isOn: Binding(get: { layout.usesSmallText }, set: { isOn in model.setLayout { $0.usesSmallText = isOn } })) {
        Label {
          Text("Small Text", tableName: "Page")
        } icon: {
          Image(systemName: "textformat.size.smaller")
        }
      }
      .accessibilityIdentifier(PageAccessibilityID.optionsSmallText)
      Toggle(isOn: Binding(get: { layout.isFullWidth }, set: { isOn in model.setLayout { $0.isFullWidth = isOn } })) {
        Label {
          Text("Full Width", tableName: "Page")
        } icon: {
          Image(systemName: "arrow.left.and.right")
        }
      }
      .accessibilityIdentifier(PageAccessibilityID.optionsFullWidth)
    }
    .disabled(!header.isEditable)
  }

  private func font(_ font: PageFont, _ title: Text, _ identifier: String) -> some View {
    ShadowMenuChoice(isSelected: !layout.hasUnknownFont && layout.font == font, identifier: identifier) {
      model.setLayout { $0.font = font }
    } title: {
      title
    }
  }

  private var decorations: some View {
    Section {
      Menu {
        CoverMenuItems(model: model, cover: header.page.cover, isNewer: header.page.hasUnknownCover)
      } label: {
        Label {
          Text("Cover", tableName: "Page")
        } icon: {
          Image(systemName: "photo")
        }
      }
      .accessibilityIdentifier(PageAccessibilityID.optionsCover)
      if header.page.summary.isEmpty {
        item(Text("Add Summary", tableName: "Page"), "text.alignleft", PageAccessibilityID.optionsSummary) { model.askForSummary() }
      }
    }
  }

  private func item(_ title: Text, _ systemImage: String, _ identifier: String, _ action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Label {
        title
      } icon: {
        Image(systemName: systemImage)
      }
    }
    .accessibilityIdentifier(identifier)
  }
}
