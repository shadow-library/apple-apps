import FolioCore
import ShadowDesignSystem
import SwiftUI

/// Where a link goes and what it says. The address field finds pages as well, so there is one place to link to anything.
struct LinkEditor: View {
  let draft: LinkDraft
  let controller: BlockTextController
  let isSheet: Bool
  @State private var address: String
  @State private var title: String
  @State private var search: PageSearch
  @FocusState private var focus: Field?

  private enum Field {
    case address, title
  }

  init(draft: LinkDraft, controller: BlockTextController, isSheet: Bool) {
    self.draft = draft
    self.controller = controller
    self.isSheet = isSheet
    _address = State(initialValue: draft.address)
    _title = State(initialValue: draft.title)
    _search = State(initialValue: PageSearch(controller.input.services?.workspace))
  }

  var body: some View {
    TextDialogFrame(
      title: Text("Link", tableName: "TextBlock"), cancelID: TextBlockAccessibilityID.linkEditorCancel, doneID: TextBlockAccessibilityID.linkEditorDone,
      isSheet: isSheet, isDoneDisabled: LinkAddress.normalized(address) == nil, cancel: close, done: finish
    ) {
      VStack(alignment: .leading, spacing: Spacing.space3) {
        field(Text("Address or page", tableName: "TextBlock")) {
          TextField(text: $address, prompt: Text("Paste an address or search pages", tableName: "TextBlock").shadowPrompt()) { Text("Address or page", tableName: "TextBlock") }
            .shadowField(isFocused: focus == .address, identifier: TextBlockAccessibilityID.linkEditorAddress)
            .focused($focus, equals: .address)
            .autocorrectionDisabled()
            #if os(iOS)
              .textInputAutocapitalization(.never)
              .keyboardType(.webSearch)
              .submitLabel(.done)
            #endif
            .onSubmit(finish)
            .shadowValidation(problem, identifier: TextBlockAccessibilityID.linkEditorProblem)
        }
        if !search.found.isEmpty { pages }
        field(Text("Title", tableName: "TextBlock")) {
          TextField(text: $title, prompt: Text("Same as the address", tableName: "TextBlock").shadowPrompt()) { Text("Title", tableName: "TextBlock") }
            .shadowField(isFocused: focus == .title, identifier: TextBlockAccessibilityID.linkEditorTitle)
            .focused($focus, equals: .title)
            .onSubmit(finish)
        }
        if draft.isLinked { actions }
      }
    }
    .onAppear { focus = .address }
    .onChange(of: address) { search.look(for: address) }
  }

  private var pages: some View {
    VStack(alignment: .leading, spacing: 0) {
      ForEach(search.found, id: \.id) { match in
        let title = PageNames.shown(match.page.title)
        Button {
          choose(match)
        } label: {
          HStack(spacing: Spacing.space2) {
            Image(systemName: PageIconView.systemImage(of: match.page.variant.known ?? .page)).foregroundStyle(ShadowColor.textSecondary).accessibilityHidden(true)
            Text(verbatim: title).lineLimit(1)
            Spacer(minLength: 0)
          }
          .shadowFont(.body)
          .foregroundStyle(ShadowColor.textPrimary)
          .frame(minHeight: ShadowDensity.current == .touch ? ShadowMetrics.tapTarget : ShadowMetrics.rowMac)
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(TextBlockAccessibilityID.linkEditorPage(match.id.text))
      }
    }
  }

  private var actions: some View {
    ViewThatFits(in: .horizontal) {
      HStack(spacing: Spacing.space2) { actionButtons }
      VStack(alignment: .leading, spacing: Spacing.space1) { actionButtons }
    }
    .buttonStyle(.shadowPlain)
    .controlSize(.small)
  }

  @ViewBuilder
  private var actionButtons: some View {
    if let url = LinkOpening.url(address) {
      Button {
        controller.leaveDialog(for: .open(url))
      } label: {
        Text("Open Link", tableName: "TextBlock")
      }
      .accessibilityIdentifier(TextBlockAccessibilityID.linkEditorOpen)
      Button {
        controller.copy(url)
      } label: {
        Text("Copy Link", tableName: "TextBlock")
      }
      .accessibilityIdentifier(TextBlockAccessibilityID.linkEditorCopy)
    }
    Button(role: .destructive) {
      close()
      controller.unlink(draft.range)
    } label: {
      Text("Remove Link", tableName: "TextBlock")
    }
    .accessibilityIdentifier(TextBlockAccessibilityID.linkEditorRemove)
  }

  private func field(_ name: Text, @ViewBuilder _ content: () -> some View) -> some View {
    VStack(alignment: .leading, spacing: Spacing.space1) {
      name.shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary).accessibilityHidden(true)
      content()
    }
  }

  private var problem: Text? {
    search.isWithoutMatches && LinkAddress.normalized(address) == nil ? Text("This isn’t an address, and no page has this name.", tableName: "TextBlock") : nil
  }

  private func close() { controller.dialog = nil }

  /// Return comes from a field or as the key of the button, and only the first of them counts.
  private func finish() {
    guard controller.dialog != nil else { return }
    guard LinkAddress.normalized(address) != nil else { return search.found.first.map(choose) ?? () }
    close()
    controller.apply(draft, address: address, title: title)
  }

  private func choose(_ match: QuickOpenMatch) {
    close()
    controller.apply(draft, page: match.id, title: PageNames.shown(match.page.title))
  }
}

/// Finds pages for what is typed as an address, as long as it does not look like one.
@MainActor
@Observable
final class PageSearch {
  private(set) var found: [QuickOpenMatch] = []
  /// Something was looked for and nothing has a name like it.
  private(set) var isWithoutMatches = false
  @ObservationIgnored private var titles: QuickOpen?
  @ObservationIgnored private var task: Task<Void, Never>?
  @ObservationIgnored private let workspace: FolioWorkspace?

  private nonisolated static let limit = 5

  init(_ workspace: FolioWorkspace?) {
    self.workspace = workspace
  }

  func look(for words: String) {
    task?.cancel()
    isWithoutMatches = false
    let words = words.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let workspace, !words.isEmpty, LinkOpening.url(words) == nil else {
      found = []
      return
    }
    task = Task { [weak self] in
      if self?.titles == nil {
        let titles = try? await workspace.read { reads in try QuickOpen.load(in: reads) }
        self?.titles = titles
      }
      guard !Task.isCancelled, let titles = self?.titles else { return }
      let matches = await Self.matches(titles, words)
      guard !Task.isCancelled else { return }
      self?.found = matches
      self?.isWithoutMatches = matches.isEmpty
    }
  }

  @concurrent
  private nonisolated static func matches(_ titles: QuickOpen, _ words: String) async -> [QuickOpenMatch] { titles.matches(for: words, limit: limit) }
}
