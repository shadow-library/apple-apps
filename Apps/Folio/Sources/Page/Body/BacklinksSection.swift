import FolioCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

/// Where the page is linked from, and where its name stands without a link.
struct BacklinksSection: View {
  let model: PageModel
  let title: String
  let isBlank: Bool
  /// Above a body that scrolls by itself, the links stand under their heading only once it is opened.
  var isFolded = false
  @State private var linked = ReadObserver<Backlinks>()
  @State private var isOpen = false
  @State private var isLooking = false
  @State private var attempts = 0

  private var groups: [Backlinks.Group] { linked.state.value?.groups ?? [] }

  var body: some View {
    let parts = BacklinksParts(isLinked: !groups.isEmpty, title: title, isBlank: isBlank, isClosed: isFolded && !isOpen)
    VStack(alignment: .leading, spacing: Spacing.space5) {
      if case .failed(let failure) = linked.state {
        ShadowCallout(
          Text("The links to this page could not be read", tableName: "Page"), message: Text(verbatim: failure.headline), intent: .warning,
          identifier: PageAccessibilityID.backlinksFailure
        ) {
          Button {
            attempts += 1
          } label: {
            Text("Try Again", tableName: "Page")
          }
          .accessibilityIdentifier(PageAccessibilityID.backlinksTryAgain)
        }
      }
      if parts.contains(.heading) { links(isShown: parts.contains(.links)) }
      if parts.contains(.mentions) { mentions }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .task(id: attempts) {
      await linked.run { [page = model.page] in model.services.workspace.observe(Backlinks.kinds) { try Backlinks.load(to: page, in: $0) } }
    }
  }

  private func links(isShown: Bool) -> some View {
    let title = Text("Linked from \(linked.state.value?.pageCount ?? 0) pages", tableName: "Page")
    return VStack(alignment: .leading, spacing: Spacing.space3) {
      if isFolded {
        FoldingHeading(title: title, isOpen: $isOpen, identifier: PageAccessibilityID.backlinks)
      } else {
        title.shadowFont(.sectionHeader).foregroundStyle(ShadowColor.textSecondary).accessibilityAddTraits(.isHeader)
      }
      if isShown {
        ForEach(groups) { MentionGroup(group: $0, link: nil) }
        if let count = linked.state.value?.pageCount, count > groups.count {
          Text("The \(groups.count) pages edited last are shown.", tableName: "Page").shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary)
        }
      }
    }
    .shadowAnimation(.fast, value: isOpen)
  }

  private var mentions: some View {
    VStack(alignment: .leading, spacing: Spacing.space3) {
      FoldingHeading(title: Text("Mentions without a link", tableName: "Page"), isOpen: $isLooking, identifier: PageAccessibilityID.mentions)
      if isLooking { UnlinkedMentions(model: model, title: title) }
    }
    .shadowAnimation(.fast, value: isLooking)
  }
}

/// What the section shows, which is nothing at all on a page that says nothing yet and that nothing links to.
nonisolated struct BacklinksParts: OptionSet {
  static let heading = BacklinksParts(rawValue: 1)
  static let links = BacklinksParts(rawValue: 2)
  static let mentions = BacklinksParts(rawValue: 4)

  let rawValue: Int
}

nonisolated extension BacklinksParts {
  private static let shortestName = 3

  init(isLinked: Bool, title: String, isBlank: Bool, isClosed: Bool) {
    self = isLinked ? isClosed ? [.heading] : [.heading, .links] : []
    // A new page has no name that could stand anywhere yet.
    if !isClosed, isLinked || !isBlank, title.count >= Self.shortestName { insert(.mentions) }
  }
}

/// A heading that shows what is below it once it is opened.
private struct FoldingHeading: View {
  let title: Text
  @Binding var isOpen: Bool
  let identifier: String
  @Environment(\.layoutDirection) private var direction

  var body: some View {
    Button {
      isOpen.toggle()
    } label: {
      HStack(spacing: Spacing.space1) {
        Image(systemName: "chevron.forward").imageScale(.small).rotationEffect(.degrees(isOpen ? direction == .rightToLeft ? -90 : 90 : 0)).accessibilityHidden(true)
        title
        Spacer(minLength: 0)
      }
      .shadowFont(.sectionHeader)
      .foregroundStyle(ShadowColor.textSecondary)
      .frame(minHeight: IconButton.side)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(.isHeader)
    .accessibilityValue(isOpen ? Text("Expanded", tableName: "Page") : Text("Collapsed", tableName: "Page"))
    .accessibilityIdentifier(identifier)
  }
}

/// The mentions are looked for only once the owner asks for them, since every text of the workspace is searched.
private struct UnlinkedMentions: View {
  let model: PageModel
  let title: String
  @State private var found = ReadObserver<[Backlinks.Group]>()
  @State private var attempts = 0

  var body: some View {
    Group {
      switch found.state {
      case .loading: ShadowLoading(Text("Looking for mentions", tableName: "Page"), extent: .inline)
      case .failed(let failure):
        ShadowCallout(
          Text("The mentions could not be read", tableName: "Page"), message: Text(verbatim: failure.headline), intent: .warning, identifier: PageAccessibilityID.mentionsFailure
        ) {
          Button {
            attempts += 1
          } label: {
            Text("Try Again", tableName: "Page")
          }
          .accessibilityIdentifier(PageAccessibilityID.mentionsTryAgain)
        }
      case .loaded(let groups) where groups.isEmpty:
        Text("No other page mentions “\(title)” without a link.", tableName: "Page").shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary)
          .accessibilityIdentifier(PageAccessibilityID.mentionsEmpty)
      case .loaded(let groups): ForEach(groups) { group in MentionGroup(group: group) { blocks in model.link(blocks, of: group.page) } }
      }
    }
    .task(id: attempts) {
      await found.run { [page = model.page] in model.services.workspace.observe(Backlinks.kinds) { try Backlinks.unlinkedMentions(of: page, in: $0) } }
    }
  }
}

/// One page that links here or names this page, with the words around each place.
private struct MentionGroup: View {
  let group: Backlinks.Group
  /// Makes links of the mentions in some blocks; nil where they are links already.
  let link: (([BlockID]) -> Void)?
  @Environment(FolioWindowModel.self) private var window

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Button {
        window.navigator.push(.page(group.page.id))
      } label: {
        PageRowLabel(page: group.page, detail: path)
      }
      .buttonStyle(.plain)
      .contextMenu { PageActionsMenu(page: group.page.id).shadowMenuContent() }
      .accessibilityIdentifier(PageAccessibilityID.mentionPage(group.page.id))
      ForEach(group.links) { mention in
        if mention.snippet != nil || mention.isCell { row(mention) }
      }
    }
  }

  private var path: Text? { group.path.isEmpty ? nil : Text(verbatim: group.path.map { PageTitle.shown($0) }.joined(separator: " / ")) }

  private func row(_ mention: Backlink) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: Spacing.space2) {
      Button {
        window.navigator.push(.page(group.page.id), focus: mention.block)
      } label: {
        words(mention).shadowFont(.callout).lineLimit(3).multilineTextAlignment(.leading).padding(.vertical, Spacing.space1)
          .frame(maxWidth: .infinity, minHeight: IconButton.side, alignment: .leading)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityIdentifier(PageAccessibilityID.mention(group.page.id, mention.place))
      if let link, let block = mention.block {
        Button {
          link([block])
        } label: {
          Text("Link", tableName: "Page")
        }
        .buttonStyle(.shadowBordered)
        .controlSize(.small)
        .accessibilityIdentifier(PageAccessibilityID.mentionLink(block))
      }
    }
    .padding(.leading, Spacing.space6)
  }

  private func words(_ mention: Backlink) -> Text {
    let snippet = mention.snippet.map { Text(SnippetWords.styled($0)) }
    guard case .cell(_, let name?) = mention.place else { return snippet ?? Text(verbatim: "") }
    let property = Text(verbatim: name).foregroundStyle(ShadowColor.textSecondary)
    return snippet.map { Text("\(property): \($0)", tableName: "Page") } ?? property
  }
}

extension Backlink {
  fileprivate var block: BlockID? { if case .block(let block) = place { block } else { nil } }
  fileprivate var isCell: Bool { if case .cell(_, _?) = place { true } else { false } }
}

/// The words around a mention, with the mention itself standing out.
enum SnippetWords {
  private static var quietDots: AttributedString {
    var dots = AttributedString("…")
    dots.foregroundColor = ShadowColor.textSecondary
    return dots
  }

  static func styled(_ snippet: TextSnippet) -> AttributedString {
    var words = AttributedString()
    var end = 0
    let units = snippet.text.utf16
    func part(_ range: Range<Int>) -> AttributedString {
      let start = units.index(units.startIndex, offsetBy: range.lowerBound)
      return AttributedString(String(snippet.text[start..<units.index(start, offsetBy: range.count)]))
    }
    func quiet(_ range: Range<Int>) {
      var plain = part(range)
      plain.foregroundColor = ShadowColor.textSecondary
      words += plain
    }
    for match in snippet.matches where match.lowerBound >= end && match.upperBound <= units.count {
      quiet(end..<match.lowerBound)
      var marked = part(match)
      marked.foregroundColor = ShadowColor.textPrimary
      marked.inlinePresentationIntent = .stronglyEmphasized
      words += marked
      end = match.upperBound
    }
    quiet(end..<units.count)
    if snippet.isCutAtStart { words = quietDots + words }
    if snippet.isCutAtEnd { words += quietDots }
    return words
  }
}
