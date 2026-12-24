import Foundation

/// What an element changes about the text in it.
struct HTMLEffect {
  var adds: TextMarks = []
  var removes: TextMarks = []
  /// `.some(nil)` takes a color away again.
  var color: FolioColor??
  var highlight: FolioColor??
  /// Whether spaces and line breaks count as they are.
  var keepsSpace: Bool?
  var isHidden = false
  /// The language of a code block inside.
  var language: String?

  var isEmpty: Bool { adds.isEmpty && removes.isEmpty && color == nil && highlight == nil && keepsSpace == nil && language == nil }

  init() {}

  init(of tag: HTMLTagToken) {
    switch tag.tag {
    case .b, .strong: adds = .bold
    case .i, .em, .cite, .dfn, .var: adds = .italic
    case .u, .ins: adds = .underline
    case .s, .strike, .del: adds = .strikethrough
    case .code, .kbd, .samp, .tt: adds = .code
    case .mark: highlight = .some(.yellow)
    case .pre: keepsSpace = true
    default: break
    }
    guard !tag.attributes.isEmpty else { return }
    readClasses(of: tag)
    if tag["hidden"] != nil { isHidden = true }
    if tag.tag == .font, let value = tag["color"], let found = HTMLColor.nearest(to: value) { color = .some(found) }
    if let style = tag["style"] { read(style, of: tag) }
  }

  func apply(to style: inout InlineStyle) {
    style.marks.subtract(removes)
    style.marks.formUnion(adds)
    if let color { style.color = color }
    if let highlight { style.highlight = highlight }
  }

  /// A block's own color, from the classes of a Notion export or ours.
  static func blockColor(of tag: HTMLTagToken) -> (color: FolioColor, isBackground: Bool)? {
    for name in tag.classes {
      if name.hasPrefix("select-value-color-"), let color = HTMLColor.named(name.dropFirst(19)) { return (color, true) }
      if name.hasPrefix("block-color-") {
        let isBackground = name.hasSuffix("_background")
        let word = name.dropFirst(12).dropLast(isBackground ? 11 : 0)
        if let color = HTMLColor.named(word) { return (color, isBackground) }
      } else if name.hasPrefix("folio-text-") || name.hasPrefix("folio-back-"), let color = FolioColor(rawValue: String(name.dropFirst(11))) {
        return (color, name.hasPrefix("folio-back-"))
      }
    }
    return nil
  }

  private mutating func readClasses(of tag: HTMLTagToken) {
    for name in tag.classes {
      if name.hasPrefix("highlight-") {
        let isBackground = name.hasSuffix("_background")
        let found = HTMLColor.named(name.dropFirst(10).dropLast(isBackground ? 11 : 0))
        guard tag.tag == .mark || found != nil else { continue }
        highlight = isBackground ? .some(found) : nil
        if !isBackground, let found { color = .some(found) }
      } else if tag.tag.isInline, name.hasPrefix("folio-text-"), let found = FolioColor(rawValue: String(name.dropFirst(11))) {
        color = .some(found)
      } else if name.hasPrefix("folio-mark-"), let found = FolioColor(rawValue: String(name.dropFirst(11))) {
        highlight = .some(found)
      }
    }
  }

  private mutating func read(_ style: String, of tag: HTMLTagToken) {
    let hasOwnColor = color != nil
    let hasOwnHighlight = highlight != nil && tag.tag != .mark
    for (name, value) in Self.declarations(in: style) {
      switch name {
      case "font-weight":
        let isBold = ["bold", "bolder"].contains(value) || (Int(value) ?? 0) >= 600
        if isBold { set(.bold, true) } else if value == "normal" || value == "lighter" || Int(value) != nil { set(.bold, false) }
      case "font-style":
        if value.hasPrefix("italic") || value.hasPrefix("oblique") { set(.italic, true) } else if value == "normal" { set(.italic, false) }
      case "text-decoration", "text-decoration-line":
        // A link is underlined everywhere, which says nothing about its words.
        if value.contains("underline"), tag.tag != .a { adds.insert(.underline) }
        if value.contains("line-through") { adds.insert(.strikethrough) }
        if value == "none", tag.tag == .u || tag.tag == .ins { adds.remove(.underline) }
      case "border-bottom": if value.contains("solid"), tag.tag.isInline, tag.tag != .a { adds.insert(.underline) }
      case "color":
        if !hasOwnColor, tag.tag != .a, let found = HTMLColor.nearest(to: value) { color = .some(found) }
      case "background", "background-color":
        if !hasOwnHighlight, tag.tag.isInline, let found = HTMLColor.nearest(to: value) { highlight = .some(found) }
      case "white-space", "white-space-collapse": keepsSpace = value.hasPrefix("pre") || value == "break-spaces"
      case "display": if value == "none" { isHidden = true }
      default: break
      }
    }
  }

  private mutating func set(_ mark: TextMarks, _ isOn: Bool) {
    if isOn {
      adds.insert(mark)
      removes.remove(mark)
    } else {
      adds.remove(mark)
      removes.insert(mark)
    }
  }

  static func declarations(in style: String) -> [(name: String, value: String)] {
    style.lowercased().split(separator: ";").compactMap { declaration in
      let parts = declaration.split(separator: ":", maxSplits: 1)
      guard parts.count == 2 else { return nil }
      return (parts[0].trimmingCharacters(in: .whitespaces), parts[1].replacing("!important", with: "").trimmingCharacters(in: .whitespaces))
    }
  }

  static func percent(_ value: String?) -> Double? {
    guard let value = value?.trimmingCharacters(in: .whitespaces), value.hasSuffix("%") else { return nil }
    return Double(value.dropLast())
  }
}
