import FolioCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

/// The views of a database and what changes the one on screen, on one line. With little width the tabs become a menu and all but the most used goes into the options.
struct DatabaseBar: View {
  let model: DatabaseModel
  let snapshot: DatabaseSnapshot
  @State private var width: CGFloat = 0
  @State private var panel: PanelPage?
  @State private var isSearching = false
  @State private var renaming: ViewRecord?
  @State private var newName = ""

  /// Below this the tabs would leave no room for themselves beside the buttons.
  private static let wide: CGFloat = 620

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: Spacing.space1) {
        if width >= Self.wide {
          ViewTabs(model: model, snapshot: snapshot, rename: rename, open: open)
        } else {
          ViewsButton(model: model, snapshot: snapshot)
          Spacer(minLength: 0)
        }
        buttons
        NewRowButton(model: model, isCompact: width < Self.wide)
      }
      .padding(.vertical, Spacing.space1)
      if isSearching || !model.query.search.isEmpty {
        SearchLine(model: model) { isSearching = false }
      }
    }
    .padding(.horizontal, model.style == .page ? Spacing.space4 : 0)
    .onGeometryChange(for: CGFloat.self) {
      $0.size.width
    } action: {
      width = $0
    }
    .shadowAlert(Text("Rename View", tableName: "Database"), isPresented: isRenaming, presenting: renaming) { view in
      TextField(text: $newName) { Text("Name", tableName: "Database") }
        .accessibilityIdentifier(DatabaseAccessibilityID.renameField)
      Button {
        let name = newName
        model.configure { writes in try await writes.renameView(view.id, to: name) }
      } label: {
        Text("Rename", tableName: "Database")
      }
      .accessibilityIdentifier(DatabaseAccessibilityID.renameConfirm)
      Button(role: .cancel) {
      } label: {
        Text("Cancel", tableName: "Database")
      }
      .accessibilityIdentifier(DatabaseAccessibilityID.renameCancel)
    }
  }

  private var isRenaming: Binding<Bool> { Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } }) }

  @ViewBuilder
  private var buttons: some View {
    let isWide = width >= Self.wide
    IconButton(title: Text("Search", tableName: "Database"), systemImage: "magnifyingglass", identifier: DatabaseAccessibilityID.barSearch, action: search)
      .barButton(isActive: !model.query.search.isEmpty)
    panelButton(
      .filter, Text("Filter", tableName: "Database"), "line.3.horizontal.decrease", DatabaseAccessibilityID.barFilter,
      isActive: model.view?.filter != nil || model.query.quickFilter != nil)
    if isWide {
      panelButton(.sort, Text("Sort", tableName: "Database"), "arrow.up.arrow.down", DatabaseAccessibilityID.barSort, isActive: model.view?.sorts.isEmpty == false)
      if snapshot.layout.groupsRows {
        let isGrouped = snapshot.grouping != nil || model.view?.grouping != nil
        panelButton(.group, Text("Group", tableName: "Database"), "rectangle.3.group", DatabaseAccessibilityID.barGroup, isActive: isGrouped)
      }
      panelButton(.properties, Text("Properties", tableName: "Database"), "list.bullet.rectangle", DatabaseAccessibilityID.barProperties, isActive: false)
    }
    panelButton(.options, Text("View Options", tableName: "Database"), "slider.horizontal.3", DatabaseAccessibilityID.barOptions, isActive: false, holds: [.icon, .layout])
  }

  /// `holds` are pages a menu elsewhere in the bar opens, which come out of this button since a menu cannot hold a popover.
  private func panelButton(_ page: PanelPage, _ title: Text, _ symbol: String, _ identifier: String, isActive: Bool, holds: [PanelPage] = []) -> some View {
    let shown = [page] + holds
    let root = panel.flatMap { shown.contains($0) ? $0 : nil } ?? page
    return IconButton(title: title, systemImage: symbol, identifier: identifier) { panel = page }
      .barButton(isActive: isActive)
      .databasePanel(root, model: model, isPresented: Binding(get: { panel.map(shown.contains) ?? false }, set: { if !$0 { panel = nil } }))
  }

  private func search() {
    let isShown = isSearching || !model.query.search.isEmpty
    isSearching = !isShown
    if isShown { model.query.search = "" }
  }

  private func open(_ view: ViewID, _ page: PanelPage) {
    model.show(view)
    panel = page
  }

  private func rename(_ view: ViewRecord) {
    newName = view.name
    renaming = view
  }
}

extension View {
  fileprivate func barButton(isActive: Bool) -> some View {
    foregroundStyle(isActive ? ShadowColor.accentText : ShadowColor.textSecondary).accessibilityAddTraits(isActive ? .isSelected : [])
  }
}

/// The views side by side. A drag or the menu puts them in order.
private struct ViewTabs: View {
  let model: DatabaseModel
  let snapshot: DatabaseSnapshot
  let rename: (ViewRecord) -> Void
  let open: (ViewID, PanelPage) -> Void

  var body: some View {
    let ids = snapshot.views.map(\.id)
    let current = model.view?.id
    // A database that no device left a view shows a table until something about it is changed.
    let views = snapshot.views.isEmpty ? [snapshot.view] : snapshot.views
    ScrollViewReader { scroll in
      ScrollView(.horizontal) {
        HStack(spacing: Spacing.space05) {
          ForEach(views) { view in
            ViewTab(model: model, view: view, isCurrent: view.id == current, ids: ids, rename: rename, open: open)
          }
          if !model.isLocked {
            AddViewMenu(model: model) {
              Label(title: { Text("Add View", tableName: "Database") }, icon: { Image(systemName: "plus") })
                .labelStyle(.iconOnly)
                .foregroundStyle(ShadowColor.textSecondary)
                .frame(minWidth: IconButton.side, minHeight: IconButton.side)
                .contentShape(Rectangle())
            }
          }
        }
      }
      .scrollIndicators(.hidden)
      .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
      .onChange(of: current, initial: true) { _, id in if let id { scroll.scrollTo(id) } }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

private struct ViewTab: View {
  let model: DatabaseModel
  let view: ViewRecord
  let isCurrent: Bool
  let ids: [ViewID]
  let rename: (ViewRecord) -> Void
  let open: (ViewID, PanelPage) -> Void
  @State private var isTargeted = false
  @State private var isHovering = false

  var body: some View {
    Button {
      model.show(view.id)
    } label: {
      HStack(spacing: Spacing.space1) {
        ViewIcon(view: view)
        Text(verbatim: DatabaseWords.name(of: view)).lineLimit(1)
      }
      .fontWeight(isCurrent ? .medium : .regular)
      .foregroundStyle(isCurrent ? ShadowColor.textPrimary : ShadowColor.textSecondary)
      .padding(.horizontal, Spacing.space3)
      .frame(minHeight: IconButton.side)
      .background(background, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
      .overlay(alignment: .leading) { if isTargeted { Capsule().fill(ShadowColor.accent).frame(width: Spacing.space05) } }
      .contentShape(Rectangle())
    }
    .buttonStyle(DragSourceButtonStyle { $0.buttonStyle(.plain) })
    .id(view.id)
    .onHover { isHovering = $0 }
    .accessibilityAddTraits(isCurrent ? .isSelected : [])
    .accessibilityIdentifier(DatabaseAccessibilityID.view(RowKey.make(view.id.uuid)))
    .contextMenu {
      Group { if !model.isLocked { menu } }
        .shadowMenuContent()
    }
    .viewReordering(!model.isLocked, model: model, view: view.id, isTargeted: $isTargeted)
  }

  private var background: Color { isCurrent ? ShadowColor.surfaceWell : isHovering ? ShadowColor.bgHover : .clear }

  @ViewBuilder
  private var menu: some View {
    Button {
      rename(view)
    } label: {
      Label(title: { Text("Rename…", tableName: "Database") }, icon: { Image(systemName: "pencil") })
    }
    .accessibilityIdentifier(DatabaseAccessibilityID.viewRename)
    Button {
      open(view.id, .icon)
    } label: {
      Label(title: { Text("Icon…", tableName: "Database") }, icon: { Image(systemName: "face.smiling") })
    }
    .accessibilityIdentifier(DatabaseAccessibilityID.viewIcon)
    Button {
      open(view.id, .layout)
    } label: {
      Label(title: { Text("Layout…", tableName: "Database") }, icon: { Image(systemName: DatabaseWords.symbol(of: view.layout)) })
    }
    .accessibilityIdentifier(DatabaseAccessibilityID.viewLayout)
    Divider()
    ViewMenuItems(model: model, view: view, ids: ids)
  }
}

extension View {
  @ViewBuilder
  fileprivate func viewReordering(_ isOn: Bool, model: DatabaseModel, view: ViewID, isTargeted: Binding<Bool>) -> some View {
    if isOn {
      draggable(DatabaseItem.view(view))
        .dropDestination(for: DatabaseItem.self) { items, _ in
          guard case .view(let moved)? = items.first, moved != view, let ids = model.snapshot?.views.map(\.id), let from = ids.firstIndex(of: moved),
            let to = ids.firstIndex(of: view)
          else { return false }
          model.configure { writes in try await writes.moveView(moved, to: from < to ? .after(view) : .before(view)) }
          return true
        } isTargeted: {
          isTargeted.wrappedValue = $0
        }
    } else {
      self
    }
  }
}

/// The view on screen by name; a tap lists the others.
private struct ViewsButton: View {
  let model: DatabaseModel
  let snapshot: DatabaseSnapshot
  @State private var isShown = false

  var body: some View {
    let view = model.view ?? snapshot.view
    Button {
      isShown = true
    } label: {
      HStack(spacing: Spacing.space2) {
        ViewIcon(view: view)
        Text(verbatim: DatabaseWords.name(of: view)).fontWeight(.medium).lineLimit(1)
        Image(systemName: "chevron.down").imageScale(.small).foregroundStyle(ShadowColor.textTertiary).accessibilityHidden(true)
      }
      .foregroundStyle(ShadowColor.textPrimary)
      .frame(minHeight: IconButton.side)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityHint(Text("Shows all views", tableName: "Database"))
    .accessibilityIdentifier(DatabaseAccessibilityID.barViews)
    .databasePanel(.views, model: model, isPresented: $isShown)
  }
}

/// Finds words in what the view shows. The rows follow after a short rest, since each search loads the view again.
private struct SearchLine: View {
  let model: DatabaseModel
  let close: () -> Void
  @State private var typed: String
  @FocusState private var isFocused: Bool

  init(model: DatabaseModel, close: @escaping () -> Void) {
    self.model = model
    self.close = close
    _typed = State(initialValue: model.query.search)
  }

  var body: some View {
    HStack(spacing: Spacing.space2) {
      TextField(text: $typed, prompt: Text("Find in this view", tableName: "Database").shadowPrompt()) { Text("Find in this view", tableName: "Database") }
        .focused($isFocused)
        .autocorrectionDisabled()
        .submitLabel(.search)
        .onSubmit { model.query.search = typed }
        #if os(macOS)
          .onExitCommand(perform: leave)
        #else
          .onKeyPress(.escape) {
            leave()
            return .handled
          }
        #endif
        .shadowField(isFocused: isFocused, identifier: DatabaseAccessibilityID.searchField)
      Button {
        leave()
      } label: {
        Text("Done", tableName: "Database")
      }
      .buttonStyle(.shadowPlain)
      .accessibilityIdentifier(DatabaseAccessibilityID.searchDone)
    }
    .padding(.bottom, Spacing.space2)
    .onAppear { isFocused = true }
    .onChange(of: model.query.search) { _, search in if search.isEmpty, !isFocused { typed = "" } }
    .task(id: typed) {
      guard typed != model.query.search else { return }
      try? await Task.sleep(for: .milliseconds(200))
      if !Task.isCancelled { model.query.search = typed }
    }
  }

  private func leave() {
    typed = ""
    model.query.search = ""
    close()
  }
}

/// Adds a row the usual way; its menu has the templates.
struct NewRowButton: View {
  let model: DatabaseModel
  let isCompact: Bool
  @State private var templates = ReadObserver<RowTemplates>()
  @State private var isManaging = false

  var body: some View {
    HStack(spacing: Spacing.space05) {
      if isCompact {
        // One button for both: a tap adds a row, a long press lists the templates.
        Menu {
          choices.shadowMenuContent()
        } label: {
          Label(title: { Text("New Row", tableName: "Database") }, icon: { Image(systemName: "plus") }).labelStyle(.iconOnly)
        } primaryAction: {
          model.addRow()
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(.shadowFilled)
        .accessibilityIdentifier(DatabaseAccessibilityID.newRow)
      } else {
        Button {
          model.addRow()
        } label: {
          Text("New Row", tableName: "Database")
        }
        .buttonStyle(.shadowFilled)
        .accessibilityIdentifier(DatabaseAccessibilityID.newRow)
        Menu {
          choices.shadowMenuContent()
        } label: {
          DatabaseMenuArrow(title: Text("New from Template", tableName: "Database"))
        }
        .databaseMenu()
        .accessibilityIdentifier(DatabaseAccessibilityID.newMenu)
      }
    }
    .controlSize(.small)
    .databasePanel(.templates, model: model, isPresented: $isManaging)
    .task {
      let (workspace, database) = (model.services.workspace, model.database)
      await templates.run({ workspace.observe([.template, .page]) { try RowTemplates.load(for: database, in: $0) } })
    }
  }

  @ViewBuilder
  private var choices: some View {
    let list = templates.state.value
    Section {
      ForEach(list?.templates ?? []) { template in
        Button {
          model.addRow(from: template)
        } label: {
          Label(title: { Text(verbatim: template.name) }, icon: { Image(systemName: template.id == list?.defaultTemplate ? "star.fill" : "doc.text") })
            .labelStyle(.titleAndIcon)
        }
        .accessibilityIdentifier(DatabaseAccessibilityID.newFromTemplate(RowKey.make(template.id.uuid)))
      }
      Button {
        model.addEmptyRow()
      } label: {
        Label(title: { Text("Empty Row", tableName: "Database") }, icon: { Image(systemName: "plus") })
          .labelStyle(.titleAndIcon)
      }
      .accessibilityIdentifier(DatabaseAccessibilityID.newEmpty)
    }
    Button {
      isManaging = true
    } label: {
      Label(title: { Text("Row Templates…", tableName: "Database") }, icon: { Image(systemName: "doc.on.doc") })
        .labelStyle(.titleAndIcon)
    }
    .accessibilityIdentifier(DatabaseAccessibilityID.newTemplates)
  }
}

struct DatabaseMenuArrow: View {
  let title: Text

  var body: some View {
    Label(title: { title }, icon: { Image(systemName: "chevron.down") })
      .labelStyle(.iconOnly)
      .imageScale(.small)
      .foregroundStyle(ShadowColor.textSecondary)
      .frame(minWidth: IconButton.side, minHeight: IconButton.side)
      .contentShape(Rectangle())
  }
}
