import Foundation

/// The kinds of note GitHub and Obsidian know, as `> [!NOTE]`, and what each is here.
struct MarkdownCallout: Hashable {
  /// Written for a callout of this color.
  let name: String
  let color: FolioColor
  let icon: String

  private static let note = MarkdownCallout(name: "NOTE", color: .blue, icon: "ℹ️")
  private static let tip = MarkdownCallout(name: "TIP", color: .green, icon: "💡")
  private static let important = MarkdownCallout(name: "IMPORTANT", color: .purple, icon: "❗")
  private static let warning = MarkdownCallout(name: "WARNING", color: .yellow, icon: "⚠️")
  private static let caution = MarkdownCallout(name: "CAUTION", color: .red, icon: "🛑")

  static func named(_ name: String) -> MarkdownCallout {
    switch name {
    case "tip", "hint", "success", "check", "done": tip
    case "important", "question", "help", "faq", "example": important
    case "warning", "attention": warning
    case "caution", "failure", "fail", "missing", "danger", "error", "bug": caution
    default: note
    }
  }

  /// The kind nearest to a callout, and whether it says all about its looks.
  static func nearest(to block: Block) -> (kind: MarkdownCallout, isExact: Bool) {
    let kind: MarkdownCallout =
      switch block.attributes.color {
      case .green, .teal: tip
      case .purple, .pink: important
      case .yellow, .orange, .brown: warning
      case .red: caution
      case .blue, .gray: note
      case nil: [tip, important, warning, caution].first { block.attributes.icon == .emoji($0.icon) } ?? note
      }
    return (kind, block.attributes.color == kind.color && block.attributes.icon == .emoji(kind.icon))
  }

  func apply(to block: inout Block) {
    block.attributes.color = color
    block.attributes.icon = .emoji(icon)
  }

  /// `[!NOTE]` at the start of a quote, with the title Obsidian allows after it.
  struct Head {
    let kind: MarkdownCallout
    let title: [UInt8]
    let rest: [UInt8]

    init?(_ text: [UInt8]) {
      guard text.count > 3, text[0] == UInt8(ascii: "["), text[1] == UInt8(ascii: "!"), let close = text.firstIndex(of: UInt8(ascii: "]")), close > 2,
        text[2..<close].allSatisfy({ MarkupByte.isLetter($0) || $0 == UInt8(ascii: "-") })
      else { return nil }
      var start = close + 1
      if start < text.count, text[start] == UInt8(ascii: "-") || text[start] == UInt8(ascii: "+") { start += 1 }
      let end = text[start...].firstIndex(of: MarkupByte.newline) ?? text.count
      kind = MarkdownCallout.named(text.text(2..<close).lowercased())
      title = Array(MarkupByte.trimmed(text[start..<end]))
      rest = end < text.count ? Array(text[(end + 1)...]) : []
    }
  }

  // A marker's arguments are `color=…` and `icon=…`, either left out when the callout has none.

  static func marker(for block: Block) -> MarkdownMarker {
    var arguments = [String]()
    if let color = block.attributes.color { arguments.append("color=" + color.rawValue) }
    switch block.attributes.icon {
    case .emoji(let icon) where fits(icon): arguments.append("icon=" + icon)
    case .symbol(let name, let color) where fits(name): arguments.append("symbol=" + name + (color.map { "," + $0.rawValue } ?? ""))
    default: break
    }
    return MarkdownMarker(name: .callout, arguments: arguments)
  }

  /// Whether a name can stand in a comment without ending it or falling apart.
  private static func fits(_ name: String) -> Bool { !name.isEmpty && !name.unicodeScalars.contains { $0.properties.isWhitespace || $0 == "-" || $0 == ">" || $0 == "," } }

  static func restore(_ marker: MarkdownMarker, on block: inout Block) {
    block.attributes.color = nil
    block.attributes.icon = nil
    for argument in marker.arguments {
      let parts = argument.split(separator: "=", maxSplits: 1).map(String.init)
      guard parts.count == 2 else { continue }
      switch parts[0] {
      case "color": block.attributes.color = FolioColor(rawValue: parts[1])
      case "icon": block.attributes.icon = .emoji(parts[1])
      case "symbol":
        let words = parts[1].split(separator: ",", maxSplits: 1).map(String.init)
        block.attributes.icon = .symbol(words[0], words.count > 1 ? FolioColor(rawValue: words[1]) : nil)
      default: break
      }
    }
  }

  /// Notion writes a callout's emoji as the first character of its text, or as a paragraph before it.
  static func takeIcon(of branch: inout BlockBranch) {
    guard var span = branch.block.text.spans.first, span.style.target == nil, let first = span.text.first, first.isEmoji else { return }
    branch.block.attributes.icon = .emoji(String(first))
    span.text = String(span.text.dropFirst().drop(while: \.isWhitespace))
    branch.block.text = RichText([span] + branch.block.text.spans.dropFirst())
    if branch.block.text.isEmpty, let next = branch.children.first, next.block.type == .paragraph, next.children.isEmpty {
      branch.block.text = next.block.text
      branch.children.removeFirst()
    }
  }
}

extension Character {
  /// Whether the character is a picture by itself, which a digit or `#` is not although Unicode lists them.
  var isEmoji: Bool {
    guard let first = unicodeScalars.first else { return false }
    return first.properties.isEmojiPresentation || (first.properties.isEmoji && unicodeScalars.contains { $0.value == 0xFE0F || $0.value == 0x20E3 })
      || (first.properties.isEmoji && first.value > 0x2000)
  }
}
