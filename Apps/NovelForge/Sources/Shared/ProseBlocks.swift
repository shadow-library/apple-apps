import Foundation
import NovelForgeCore
import ShadowReading

nonisolated enum ProseBlocks {
  /// The blocks a reading app shows for the same text. Prose joins the lines of a paragraph; a chat message or a note keeps them.
  static func parse(_ markdown: String, keepsLineBreaks: Bool = true) -> [Block] {
    let text = ProseMarkdown.sanitize(markdown)
    return (try? MarkdownParser(keepsLineBreaks: keepsLineBreaks).parse(text)) ?? [.paragraph([.text(text)])]
  }

  /// Model-written and synced prose can carry links steered by injected text, so none is tappable: a link reads as its text, followed by its web or mail
  /// target in plain text when the text does not already show it.
  static func attributed(_ runs: [InlineRun]) -> AttributedString {
    runs.reduce(into: AttributedString()) { $0 += attributed($1, intent: []) }
  }

  static func shownTarget(of link: LinkTarget) -> String? {
    switch link.kind {
    case .web: link.destination
    case .mail: String(link.destination.dropFirst("mailto:".count))
    case .refused: nil
    }
  }

  private static func attributed(_ run: InlineRun, intent: InlinePresentationIntent) -> AttributedString {
    switch run {
    case .text(let text): styled(text, intent)
    case .code(let text): styled(text, intent.union(.code))
    case .emphasis(let runs): joined(runs, intent: intent.union(.emphasized))
    case .strong(let runs): joined(runs, intent: intent.union(.stronglyEmphasized))
    case .strikethrough(let runs): joined(runs, intent: intent.union(.strikethrough))
    case .lineBreak: styled("\n", intent)
    case .footnote(let number): styled(superscript(number), intent)
    case .link(let runs, let target):
      if let shown = shownTarget(of: target), !runs.plainText.contains(shown) {
        joined(runs, intent: intent) + styled(" (\(shown))", intent)
      } else {
        joined(runs, intent: intent)
      }
    }
  }

  private static func joined(_ runs: [InlineRun], intent: InlinePresentationIntent) -> AttributedString {
    runs.reduce(into: AttributedString()) { $0 += attributed($1, intent: intent) }
  }

  private static func styled(_ text: String, _ intent: InlinePresentationIntent) -> AttributedString {
    var piece = AttributedString(text)
    if !intent.isEmpty { piece.inlinePresentationIntent = intent }
    return piece
  }

  static func superscript(_ number: Int) -> String {
    let digits = Array("⁰¹²³⁴⁵⁶⁷⁸⁹")
    return String(String(number).compactMap(\.wholeNumberValue).map { digits[$0] })
  }
}
