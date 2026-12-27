import FolioCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

/// A folder: its header, and what is in it in the owner's own order.
struct PageFolderView: View {
  let model: PageModel
  let contents: PageContents
  /// The order while a move is being saved, so that a row stays where it was let go.
  @State private var order: FolderOrder?

  private var header: PageHeader { contents.header }
  private var layout: PageLayout { header.page.layout }
  private var isEditable: Bool { header.isEditable }

  private var pages: [PageSummary] {
    let stored = header.children.map(\.page)
    guard let order else { return stored }
    let found = Dictionary(stored.map { ($0.id, $0) }) { first, _ in first }
    return order.pages.compactMap { found[$0] }
  }

  var body: some View {
    let pages = pages
    List {
      Group {
        VStack(alignment: .leading, spacing: Spacing.space4) {
          PageHeaderView(model: model, contents: contents)
          if !pages.isEmpty { heading(pages.count) }
        }
        .padding(.bottom, Spacing.space2)
        .pageFrame(layout)
        ForEach(pages) { row($0) }
          .onMove(perform: isEditable ? { move($0, to: $1) } : nil)
        ending(isEmpty: pages.isEmpty).pageFrame(layout)
      }
      .listRowInsets(EdgeInsets())
      .listRowSeparator(.hidden)
      .listRowBackground(Color.clear)
    }
    .listStyle(.plain)
    .environment(\.defaultMinListRowHeight, 0)
    .contentMargins(.bottom, Spacing.space10, for: .scrollContent)
    .scrollDisabled(model.coverPlace != nil)
    .scrollDismissesKeyboard(.interactively)
    .onScrollGeometryChange(for: CGFloat.self, of: { ($0.contentOffset.y + $0.contentInsets.top).rounded() }) { model.scrolled(to: $1) }
    .onChange(of: header.children) { order = nil }
    .onAppear {
      if model.title.text.isEmpty, isEditable, header.standing == .live, pages.isEmpty { model.titleRequest = .all }
    }
  }

  private func heading(_ count: Int) -> some View {
    HStack {
      Text("\(count) items", tableName: "Page").shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary)
      Spacer()
      if isEditable { addMenu }
    }
    .frame(minHeight: IconButton.side)
  }

  private var addMenu: some View {
    Menu {
      FolderAddItems(model: model).shadowMenuContent()
    } label: {
      Label {
        Text("Add", tableName: "Page")
      } icon: {
        Image(systemName: "plus")
      }
      .labelStyle(.titleAndIcon)
    }
    .menuStyle(.button)
    .menuIndicator(.hidden)
    .buttonStyle(.shadowPlain)
    .controlSize(.small)
    .fixedSize()
    .accessibilityIdentifier(PageAccessibilityID.folderAdd)
  }

  private func row(_ page: PageSummary) -> some View {
    opening(page)
      .contextMenu {
        Group {
          if isEditable {
            Section {
              step(page, by: -1, Text("Move Up", tableName: "Page"), "arrow.up", PageAccessibilityID.folderMoveUp)
              step(page, by: 1, Text("Move Down", tableName: "Page"), "arrow.down", PageAccessibilityID.folderMoveDown)
            }
          }
          PageActionsMenu(page: page.id)
        }
        .shadowMenuContent()
      }
      .accessibilityActions {
        if isEditable {
          step(page, by: -1, Text("Move Up", tableName: "Page"), "arrow.up", PageAccessibilityID.folderMoveUp)
          step(page, by: 1, Text("Move Down", tableName: "Page"), "arrow.down", PageAccessibilityID.folderMoveDown)
        }
      }
      .accessibilityIdentifier(PageAccessibilityID.folderPage(page.id))
      .pageFrame(layout)
  }

  /// On the Mac a button would keep the press that a drag of the row begins with.
  private func opening(_ page: PageSummary) -> some View {
    #if os(macOS)
      PageRowLabel(page: page)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .onRowClick { model.navigator.push(.page(page.id)) }
    #else
      Button {
        model.navigator.push(.page(page.id))
      } label: {
        PageRowLabel(page: page)
      }
      .buttonStyle(.plain)
    #endif
  }

  private func ending(isEmpty: Bool) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      if isEmpty { empty }
      if header.standing == .live { BacklinksSection(model: model, title: header.page.title, isBlank: true).padding(.top, Spacing.space6) }
    }
  }

  private var empty: some View {
    ShadowContentUnavailable(
      Text("Nothing in this folder yet", tableName: "Page"), systemImage: "folder",
      message: Text("Pages, databases and folders you add stay in your own order.", tableName: "Page"),
      identifier: PageAccessibilityID.folderEmpty
    ) {
      if isEditable {
        Button {
          model.addPage()
        } label: {
          Text("New Page", tableName: "Page")
        }
        .buttonStyle(.shadowFilled)
        .accessibilityIdentifier(PageAccessibilityID.folderNewPage)
        addMenu
      }
    }
    .padding(.vertical, Spacing.space8)
  }

  private func step(_ page: PageSummary, by step: Int, _ title: Text, _ systemImage: String, _ identifier: String) -> some View {
    Button {
      var changed = FolderOrder(pages.map(\.id))
      save(changed.step(page.id, by: step), changed)
    } label: {
      Label {
        title
      } icon: {
        Image(systemName: systemImage)
      }
    }
    .disabled(!FolderOrder(pages.map(\.id)).canStep(page.id, by: step))
    .accessibilityIdentifier(identifier)
  }

  private func move(_ indices: IndexSet, to destination: Int) {
    var changed = FolderOrder(pages.map(\.id))
    save(changed.move(indices, to: destination), changed)
  }

  private func save(_ move: FolderOrder.Move?, _ changed: FolderOrder) {
    guard let move else { return }
    order = changed
    model.window.perform(PageErrors.headline) { [writes = model.writes, folder = model.page] in
      // Without a change of the pages nothing else would let go of the order that was not saved.
      do { if try await writes.move(move.pages, to: .page(folder), at: move.position).isEmpty { order = nil } } catch {
        order = nil
        throw error
      }
    }
  }
}

/// What can be made in a folder.
struct FolderAddItems: View {
  let model: PageModel

  var body: some View {
    item(Text("New Page", tableName: "Page"), "doc.badge.plus", PageAccessibilityID.folderAddPage) { model.addPage() }
    item(Text("New Folder", tableName: "Page"), "folder.badge.plus", PageAccessibilityID.folderAddFolder) { model.addFolder() }
    item(Text("New Database", tableName: "Page"), "tablecells.badge.ellipsis", PageAccessibilityID.folderAddDatabase) { model.addDatabasePage() }
    Divider()
    item(Text("New from Template…", tableName: "Page"), "square.on.square.dashed", PageAccessibilityID.folderAddTemplate) {
      model.navigator.sheet = .templatePicker(.newPage(.page(model.page)))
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
