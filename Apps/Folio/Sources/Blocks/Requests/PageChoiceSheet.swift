import FolioCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

/// Finds the page that a link, a mention or a database view is about, or that blocks go to: a few letters and Return, or a click. Databases and their rows are pages
/// here as well.
struct PageChoiceSheet: View {
  let context: BlockContext
  let purpose: BlockSheet.PagePurpose
  @State private var titles = ReadObserver<QuickOpen>()
  @State private var attempt = 0
  @State private var query = ""
  @State private var chosen: PageID?
  @FocusState private var isSearching: Bool
  @Environment(FolioServices.self) private var services
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    let matches = matches
    VStack(spacing: 0) {
      TextField(text: $query) { Text("Find a page", tableName: "Blocks") }
        .focused($isSearching)
        .autocorrectionDisabled()
        .submitLabel(.done)
        .onSubmit { if let match = matches.first(where: { $0.id == chosen }) ?? matches.first { take(match) } }
        .onKeyPress(.downArrow) { step(1, matches) }
        .onKeyPress(.upArrow) { step(-1, matches) }
        .shadowField(isFocused: isSearching, identifier: BlocksAccessibilityID.pageField)
        .padding(.horizontal, Spacing.space4)
        .padding(.bottom, Spacing.space2)
      list(matches)
    }
    .frame(maxWidth: .infinity, minHeight: 360)
    .onAppear { isSearching = true }
    .task(id: attempt) { await titles.run { services.workspace.observe([.page]) { try QuickOpen.load(in: $0) } } }
    .shadowSheetHeader(title, contentInsets: .none, cancel: ShadowSheetCancel(Text("Cancel", tableName: "Blocks"), identifier: BlocksAccessibilityID.pageCancel) { dismiss() })
    .shadowSheetStyle(.form)
  }

  @ViewBuilder
  private func list(_ matches: [QuickOpenMatch]) -> some View {
    switch titles.state {
    case .loading: ShadowLoading(Text("Loading", tableName: "Blocks"))
    case .failed(let failure):
      ShadowContentUnavailable(
        Text(verbatim: failure.headline), kind: .error, message: failure.detail.map { Text(verbatim: $0) }, identifier: BlocksAccessibilityID.pageFailure
      ) {
        Button {
          attempt += 1
        } label: {
          Text("Try Again", tableName: "Blocks")
        }
        .buttonStyle(.shadowBordered)
        .accessibilityIdentifier(BlocksAccessibilityID.pageTryAgain)
      }
    case .loaded:
      ScrollViewReader { proxy in
        ScrollView {
          LazyVStack(spacing: 0) {
            ForEach(matches) { match in
              PageChoiceRow(match: match, isChosen: match.id == (chosen ?? matches.first?.id)) { take(match) }
            }
            if matches.isEmpty { empty.foregroundStyle(ShadowColor.textSecondary).padding(Spacing.space6).accessibilityIdentifier(BlocksAccessibilityID.pageEmpty) }
          }
          .padding(.horizontal, Spacing.space2)
          .padding(.bottom, Spacing.space4)
        }
        .scrollDismissesKeyboard(.interactively)
        .onChange(of: query) { chosen = nil }
        .onChange(of: chosen) { _, chosen in if let chosen { proxy.scrollTo(chosen) } }
      }
    }
  }

  private var empty: Text {
    if !query.isEmpty { return Text("No page matches", tableName: "Blocks") }
    return purpose == .database ? Text("There is no database yet", tableName: "Blocks") : Text("There is no other page yet", tableName: "Blocks")
  }

  private var title: Text {
    switch purpose {
    case .link: Text("Link to Page", tableName: "Blocks")
    case .mention: Text("Mention a Page", tableName: "Blocks")
    case .database: Text("Show a Database", tableName: "Blocks")
    case .move: Text("Move to Page", tableName: "Blocks")
    }
  }

  private var matches: [QuickOpenMatch] {
    guard let titles = titles.state.value else { return [] }
    return PageChoice.matches(for: query, in: titles, purpose: purpose, from: context.model.page)
  }

  private func step(_ count: Int, _ matches: [QuickOpenMatch]) -> KeyPress.Result {
    guard !matches.isEmpty else { return .ignored }
    let now = matches.firstIndex { $0.id == chosen } ?? 0
    chosen = matches[min(max(now + count, 0), matches.count - 1)].id
    return .handled
  }

  private func take(_ match: QuickOpenMatch) {
    let (model, page) = (context.model, match.page.id)
    let name = match.page.title.isEmpty ? String(localized: "Untitled", table: "Blocks") : match.page.title
    switch purpose {
    case .link:
      var block = Block(.pageLink)
      block.attributes.page = page
      model.insert(block)
    case .mention: model.mention(.page(page), named: name)
    case .database: show(page)
    case .move(let blocks): context.surface.move(blocks, of: model, to: page, titled: name)
    }
    dismiss()
  }

  /// A block that has lost its database takes the new one; otherwise a view of it is put at the caret.
  private func show(_ database: PageID) {
    let model = context.model
    if case .blocks(let ids) = model.editor.selection, ids.count == 1, let id = ids.first, let block = model.editor.tree[id], block.type == .known(.databaseView),
      block.attributes.page == nil
    {
      model.perform { $0.updateAttributes(of: [id]) { $0.page = database } }
    } else {
      var block = Block(.databaseView)
      block.attributes.page = database
      model.insert(block)
    }
  }
}

nonisolated enum PageChoice {
  private static let shown = 60

  static func matches(for text: String, in titles: QuickOpen, purpose: BlockSheet.PagePurpose, from page: PageID) -> [QuickOpenMatch] {
    let found = titles.matches(for: text, limit: titles.count).lazy.filter { suits($0.page, purpose, from: page) }
    return Array(found.prefix(shown))
  }

  static func suits(_ page: PageSummary, _ purpose: BlockSheet.PagePurpose, from here: PageID) -> Bool {
    switch purpose {
    case .link, .mention: page.id != here
    case .database: page.variant == .known(.database)
    // Only a page with text of its own takes blocks, and a locked one takes none.
    case .move: page.id != here && page.variant == .known(.page) && !page.isLocked
    }
  }
}

private struct PageChoiceRow: View {
  let match: QuickOpenMatch
  let isChosen: Bool
  let choose: () -> Void

  var body: some View {
    Button(action: choose) {
      HStack(spacing: Spacing.space3) {
        PageIconView(icon: match.page.icon, variant: match.page.variant.known ?? .page)
        VStack(alignment: .leading, spacing: 0) {
          Text(verbatim: match.page.title.isEmpty ? String(localized: "Untitled", table: "Blocks") : match.page.title).shadowFont(.body).lineLimit(1)
          if !match.path.isEmpty {
            Text(verbatim: match.path.map { $0.title.isEmpty ? String(localized: "Untitled", table: "Blocks") : $0.title }.joined(separator: " / "))
              .shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary).lineLimit(1).truncationMode(.middle)
          }
        }
        Spacer(minLength: 0)
      }
      .padding(.horizontal, Spacing.space2)
      .padding(.vertical, Spacing.space1)
      .frame(minHeight: IconButton.side)
      .background { if isChosen { RoundedRectangle(cornerRadius: Radius.md, style: .continuous).fill(ShadowColor.accentSoft) } }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(isChosen ? .isSelected : [])
    .accessibilityIdentifier(BlocksAccessibilityID.pageChoice(match.page.id))
  }
}
