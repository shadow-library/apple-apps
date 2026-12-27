import FolioCore
import ShadowDesignSystem
import SwiftUI

/// What the owner has to know before anything else on the page: why it cannot be edited, and what it is a part of.
struct PageBanners: View {
  let model: PageModel
  let contents: PageContents
  @State private var isDeleting = false

  private var header: PageHeader { contents.header }

  var body: some View {
    ConflictBanner(page: model.page)
    switch header.standing {
    case .trashed: trash
    case .template(let template):
      if model.navigator.place != .template(template) { templateBanner(template) }
      if header.page.isLocked { lock }
    case .live, .absent: if header.page.isLocked { lock }
    }
  }

  private var trash: some View {
    ShadowCallout(
      Text("This page is in the trash", tableName: "Page"), message: trashMessage, intent: .warning, systemImage: "trash", identifier: PageAccessibilityID.trashBanner
    ) {
      ShadowFlowLayout(spacing: Spacing.space2, lineSpacing: Spacing.space2) {
        Button {
          model.restore()
        } label: {
          Text("Restore", tableName: "Page")
        }
        .accessibilityIdentifier(PageAccessibilityID.trashRestore)
        Button {
          isDeleting = true
        } label: {
          Text("Delete Forever…", tableName: "Page")
        }
        .accessibilityIdentifier(PageAccessibilityID.trashDelete)
      }
    }
    .shadowConfirmationDialog(
      Text("Delete “\(PageTitle.shown(header.page.title))” forever?", tableName: "Page"), isPresented: $isDeleting, titleVisibility: .visible
    ) {
      Button(role: .destructive) {
        model.deleteForever()
      } label: {
        Text("Delete Forever", tableName: "Page")
      }
      .shadowDestructiveDialogAction()
      .accessibilityIdentifier(PageAccessibilityID.trashDeleteConfirm)
      Button(role: .cancel) {
      } label: {
        Text("Cancel", tableName: "Page")
      }
      .shadowDialogCancelAction()
      .accessibilityIdentifier(PageAccessibilityID.trashDeleteCancel)
    } message: {
      Text("The page and everything inside it go from all your devices. This can’t be undone.", tableName: "Page")
    }
  }

  private var trashMessage: Text {
    guard let outer = header.trashedWith else { return Text("You can read it, and restore it to edit it.", tableName: "Page") }
    return Text("It went there with “\(PageTitle.shown(outer))”. Restored on its own, it goes to the top of your workspace.", tableName: "Page")
  }

  private var lock: some View {
    ShadowCallout(
      Text("This page is locked", tableName: "Page"), message: Text("Unlock it to change its title or its text.", tableName: "Page"), intent: .neutral, systemImage: "lock",
      identifier: PageAccessibilityID.lockBanner
    ) {
      Button {
        model.setLocked(false)
      } label: {
        Text("Unlock", tableName: "Page")
      }
      .accessibilityIdentifier(PageAccessibilityID.lockUnlock)
    }
  }

  private func templateBanner(_ template: TemplateID) -> some View {
    ShadowCallout(
      Text("This is part of a template", tableName: "Page"), message: templateMessage, intent: .info, systemImage: "square.on.square.dashed",
      identifier: PageAccessibilityID.templateBanner
    ) {
      Button {
        model.navigator.open(.template(template))
      } label: {
        Text("Open Template", tableName: "Page")
      }
      .accessibilityIdentifier(PageAccessibilityID.templateOpen)
    }
  }

  private var templateMessage: Text {
    guard let name = contents.template, !name.isEmpty else { return Text("What you change here changes every page made from it later.", tableName: "Page") }
    return Text("What you change here changes every page made from “\(name)” later.", tableName: "Page")
  }
}
