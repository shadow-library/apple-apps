import Foundation
import ShadowCore

/// Fills in the variables of every kind of text a page holds. What `value` does not know stays as it was typed.
struct TemplateFiller {
  let language: TemplateLanguage
  /// Asked with what stands between the braces.
  let value: (String) -> TemplateValue?

  func fill(_ text: String) -> String { fill(text) { $0 } }

  /// A page's title is one line.
  func fillTitle(_ text: String) -> String {
    Self.mayHoldVariables(text) ? Self.line(fill(text)) : text
  }

  static func line(_ text: String) -> String { text.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces) }

  /// What goes into an address is escaped, unless the address is nothing but the variable.
  func fillAddress(_ text: String) -> String {
    soleValue(of: text).map { $0.text(in: language).trimmingCharacters(in: .whitespacesAndNewlines) }
      ?? fill(text) { $0.addingPercentEncoding(withAllowedCharacters: Self.unescaped) ?? $0 }
  }

  /// The value of a text that is one variable and nothing else.
  func soleValue(of text: String) -> TemplateValue? {
    guard Self.mayHoldVariables(text) else { return nil }
    let units = Array(text.trimmingCharacters(in: .whitespacesAndNewlines).utf16)
    let tokens = VariableToken.tokens(in: units)
    guard tokens.count == 1, tokens[0].range == 0..<units.count, case .variable(let body) = tokens[0].kind else { return nil }
    return value(body)
  }

  /// A date with no format of its own becomes a date mention where text can hold one: outside code and outside a link.
  func fill(_ text: RichText, mentions: Bool = true) -> RichText {
    guard text.spans.contains(where: Self.mayHoldVariables) else { return text }
    var result = [InlineSpan]()
    var run = [InlineSpan]()
    for span in text.spans {
      guard span.style.isMention else {
        run.append(span)
        continue
      }
      result += fill(run, mentions: mentions)
      run = []
      let label = fill(span.text)
      result.append(InlineSpan(label.isEmpty ? span.text : label, span.style))
    }
    result += fill(run, mentions: mentions)
    return RichText(result).mappingTargets { target in if case .url(let address) = target { .url(fillAddress(address)) } else { target } }
  }

  func fill(_ block: Block) -> Block {
    var filled = block
    let isCode = block.type == .code
    filled.text = fill(block.text, mentions: !isCode)
    let attributes = block.attributes
    if !attributes.caption.isEmpty { filled.attributes.caption = fill(attributes.caption) }
    if let cells = attributes.members["cells"]?.objectValue {
      // A cell this build cannot read stays as it is stored.
      filled.attributes.members["cells"] = .object(cells.mapValues { stored in RichText(stored: stored).map { fill($0).stored } ?? stored })
    }
    if let address = attributes.url { filled.attributes.url = fillAddress(address) }
    if let title = attributes.linkTitle { filled.attributes.linkTitle = fill(title) }
    if let summary = attributes.linkSummary { filled.attributes.linkSummary = fill(summary) }
    return filled
  }

  /// A row's value. A variable typed into a date, number, checkbox or choice column becomes a value of that column, and one that turns out empty leaves the cell empty.
  func fill(_ cell: CellValue, of property: PropertyRecord?, options: [OptionRecord]) -> CellValue? {
    switch cell {
    case .text(let text):
      let filled = fill(text)
      guard filled != text else { return cell }
      guard let type = property?.type.known, type != .text else { return .text(filled) }
      let value = soleValue(of: text.plain) ?? .text(filled.plain)
      return value.isBlank && type != .checkbox ? nil : self.cell(value, type: type, options: options.filter { $0.property == property?.id }) ?? .text(filled)
    case .url(let address): return .url(fillAddress(address))
    case .email(let text): return .email(fill(text))
    case .phone(let text): return .phone(fill(text))
    case .number, .option, .options, .date, .checkbox, .files, .relation, .unknown: return cell
    }
  }

  private func cell(_ value: TemplateValue, type: PropertyType, options: [OptionRecord]) -> CellValue? {
    let text = value.text(in: language).trimmingCharacters(in: .whitespacesAndNewlines)
    switch type {
    case .date:
      if case .date(let date, _) = value { return .date(date) }
      return DateValue(text).map { .date($0) }
    case .number:
      if case .number(let number) = value { return .number(number) }
      return DecimalText.number(text).map { .number($0) }
    case .checkbox:
      if case .flag(let isOn) = value { return .checkbox(isOn) }
      return FormField.flag(text).map { .checkbox($0) }
    case .select, .status: return option(named: text, in: options).map { .option($0) }
    case .multiSelect: return option(named: text, in: options).map { .options([$0]) }
    case .url: return .url(text)
    case .email: return .email(text)
    case .phone: return .phone(text)
    case .text, .files, .relation, .rollup, .formula, .createdTime, .editedTime: return nil
    }
  }

  private func option(named name: String, in options: [OptionRecord]) -> OptionID? {
    options.first { $0.name.compare(name, options: .caseInsensitive) == .orderedSame }?.id
  }

  private func fill(_ text: String, _ change: (String) -> String) -> String {
    guard Self.mayHoldVariables(text) else { return text }
    let units = Array(text.utf16)
    var result = ""
    var position = 0
    func literal(to end: Int) { result += String(decoding: units[position..<end], as: UTF16.self) }
    for token in VariableToken.tokens(in: units) {
      var inserted = ""
      if case .variable(let body) = token.kind {
        guard let value = value(body) else { continue }
        inserted = change(value.text(in: language))
      }
      literal(to: token.range.lowerBound)
      result += inserted
      position = token.range.upperBound
    }
    literal(to: units.count)
    return result
  }

  /// Neighbouring spans without a mention, read as one text, so that a variable whose braces are styled differently from its name still counts.
  private func fill(_ run: [InlineSpan], mentions: Bool) -> [InlineSpan] {
    let units = run.flatMap { Array($0.text.utf16) }
    var ends = [Int]()
    for span in run { ends.append((ends.last ?? 0) + span.text.utf16.count) }
    var result = [InlineSpan]()
    var index = 0
    var position = 0
    func literal(to end: Int) {
      while position < end {
        while ends[index] <= position { index += 1 }
        let stop = min(end, ends[index])
        result.append(InlineSpan(String(decoding: units[position..<stop], as: UTF16.self), run[index].style))
        position = stop
      }
    }
    for token in VariableToken.tokens(in: units) {
      guard case .variable(let body) = token.kind else {
        literal(to: token.range.lowerBound)
        position = token.range.upperBound
        continue
      }
      guard let value = value(body) else { continue }
      literal(to: token.range.lowerBound)
      while ends[index] <= position { index += 1 }
      result.append(span(value, run[index].style, mentions: mentions))
      position = token.range.upperBound
    }
    literal(to: units.count)
    return result
  }

  private func span(_ value: TemplateValue, _ style: InlineStyle, mentions: Bool) -> InlineSpan {
    var style = style
    if case .date(let date, nil) = value, mentions, style.target == nil, !style.marks.contains(.code) { style.target = .date(date) }
    return InlineSpan(value.text(in: language), style)
  }

  private static let unescaped = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~/:@")

  private static func mayHoldVariables(_ text: String) -> Bool { text.utf8.contains(UInt8(ascii: "{")) }

  private static func mayHoldVariables(_ span: InlineSpan) -> Bool {
    if case .url(let address) = span.style.target, mayHoldVariables(address) { return true }
    return mayHoldVariables(span.text)
  }
}
