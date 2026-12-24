import ShadowCore

/// What can be put in at a caret in a typed formula, best match first.
public struct FormulaCompletion: Hashable, Sendable {
  public enum Subject: Hashable, Sendable {
    case property(FieldKey)
    case function(FormulaFunction)
    /// `true`, `false` and `empty`.
    case constant
    /// A name from `let`, `current` or `index`.
    case variable
  }

  public struct Item: Hashable, Sendable, Identifiable {
    public let subject: Subject
    /// What a list shows: a property's or a function's name.
    public let label: String
    public let insertion: String
    /// Where the caret goes, in UTF-16 units from the start of the insertion.
    public let caret: Int

    public var id: String {
      switch subject {
      case .property(let key): "property.\(key.text)"
      case .function(let function): "function.\(function.rawValue)"
      case .constant: "constant.\(label)"
      case .variable: "variable.\(label)"
      }
    }
  }

  /// The call the caret is in, for showing what comes next.
  public struct Call: Hashable, Sendable {
    public let function: FormulaFunction
    /// Which argument, from 0; in a method call the value before the point is 0.
    public let argument: Int
  }

  /// What an item replaces; empty at a caret where nothing is typed yet.
  public let range: Range<Int>
  public let items: [Item]
  public let call: Call?

  /// `caret` is a UTF-16 offset into the typed text.
  public init(_ typed: String, caret: Int, text: FormulaText) {
    let length = typed.utf16.count
    let caret = min(max(caret, 0), length)
    let context = FormulaCaret(typed, caret)
    call = context.call
    switch context.place {
    case .nowhere:
      range = caret..<caret
      items = []
    case .propertyName(let partial, let whole):
      range = whole
      items = Self.ranked(text.fields.map { Self.item($0, text) }, by: partial)
    case .method(let partial, let whole):
      range = whole
      items = Self.ranked(FormulaFunction.allCases.filter(\.isMethod).map { Self.item($0, asMethod: true, isCalled: context.isCalled) }, by: partial)
    case .word(let partial, let whole):
      let properties = text.fields.map { Self.item($0, text) }
      let spaced = context.phrases.lazy.map { phrase in (phrase.range, Self.ranked(properties, by: phrase.text)) }.first { !$0.1.isEmpty }
      if let spaced {
        (range, items) = spaced
      } else {
        let variables = context.variables.map { Item(subject: .variable, label: $0, insertion: $0, caret: $0.utf16.count) }
        let functions = FormulaFunction.allCases.map { Self.item($0, asMethod: false, isCalled: context.isCalled) }
        let constants = FormulaConstant.allCases.map { Item(subject: .constant, label: $0.rawValue, insertion: $0.rawValue, caret: $0.rawValue.utf16.count) }
        range = whole
        items = Self.ranked(variables + properties + functions + constants, by: partial)
      }
    }
  }

  private static func item(_ field: FormulaField, _ text: FormulaText) -> Item {
    let name = text.name(of: field.key)
    let insertion = "\(FormulaFunction.prop.rawValue)(\(FormulaLexer.quoted(name)))"
    return Item(subject: .property(field.key), label: name, insertion: insertion, caret: insertion.utf16.count)
  }

  /// The caret goes between the brackets when there is something to put there.
  private static func item(_ function: FormulaFunction, asMethod: Bool, isCalled: Bool) -> Item {
    let name = function.rawValue
    if isCalled { return Item(subject: .function(function), label: name, insertion: name, caret: name.utf16.count) }
    let insertion = function == .prop ? name + "(\"\")" : name + "()"
    let takesMore = function.signature.parameters.count > (asMethod ? 1 : 0)
    return Item(subject: .function(function), label: name, insertion: insertion, caret: function == .prop ? insertion.utf16.count - 2 : insertion.utf16.count - (takesMore ? 1 : 0))
  }

  private static func ranked(_ items: [Item], by partial: String) -> [Item] {
    let partial = FormulaText.folded(partial)
    guard !partial.isEmpty else { return items }
    let scored = items.enumerated().compactMap { index, item in rank(of: item.label, for: partial).map { (rank: $0, index: index, item: item) } }
    return scored.sorted { ($0.rank, $0.index) < ($1.rank, $1.index) }.map(\.item)
  }

  /// The name starts with it, then a word in the name does, then it is somewhere in the name.
  private static func rank(of label: String, for partial: String) -> Int? {
    let name = FormulaText.folded(label)
    if name == partial { return 0 }
    if name.hasPrefix(partial) { return 1 }
    if words(of: label).contains(where: { $0.hasPrefix(partial) }) || name.contains(" " + partial) { return 2 }
    return name.contains(partial) ? 3 : nil
  }

  /// `dateBetween` is "date" and "between".
  private static func words(of label: String) -> [String] {
    var words = [""]
    for character in label {
      if character.isUppercase || character.isWhitespace { words.append("") }
      words[words.count - 1] += character.lowercased()
    }
    return words
  }
}

/// Where a caret stands in a formula that is still being typed, read from the tokens before it.
private struct FormulaCaret {
  enum Place {
    case nowhere
    case propertyName(partial: String, Range<Int>)
    case method(partial: String, Range<Int>)
    case word(partial: String, Range<Int>)
  }

  /// A bracket that is open at the caret.
  private struct Frame {
    var function: FormulaFunction?
    var argument = 0
    var variables = [String]()
  }

  private static let longestPhrase = 6

  private(set) var place = Place.nowhere
  /// Words before the caret that can be the start of a name with spaces, the longest first.
  private(set) var phrases = [(text: String, range: Range<Int>)]()
  /// Whether a bracket already follows the word at the caret.
  private(set) var isCalled = false
  private var frames = [Frame()]

  var call: FormulaCompletion.Call? {
    frames.last { $0.function != nil }.flatMap { frame in frame.function.map { FormulaCompletion.Call(function: $0, argument: frame.argument) } }
  }

  /// The innermost first.
  var variables: [String] {
    var seen = Set<String>()
    return frames.reversed().flatMap { frame -> [String] in
      let items = frame.function?.visitsItems == true && frame.argument > 0 ? ["current", "index"] : []
      return frame.variables.reversed() + items
    }.filter { seen.insert($0).inserted }
  }

  init(_ typed: String, _ caret: Int) {
    let lexer = FormulaLexer(typed)
    let isInComment = lexer.comments.contains { $0.lowerBound < caret && caret < $0.upperBound } || (lexer.issue?.fault == .openComment && lexer.comments.last?.upperBound == caret)
    // Behind something that cannot be read nothing is known.
    if isInComment || lexer.issue.map({ $0.range.upperBound <= caret && $0.fault != .openText && $0.fault != .openComment }) == true { return }
    let tokens = lexer.tokens
    let before = tokens.prefix { $0.range.upperBound < caret || ($0.range.upperBound == caret && $0.name == nil && !isOpenText($0, lexer)) }
    for index in before.indices { read(tokens, at: index) }
    let previous = before.last
    let next = before.count < tokens.count ? tokens[before.count] : nil
    // A name that is being made up here is none of those that exist.
    if previous?.symbol == .open, let function = frames.last?.function, function == .let || function == .lets { return }
    if let next, next.range.lowerBound < caret {
      if next.text != nil {
        guard before.count > 1, previous?.symbol == .open, tokens[before.count - 2].isProperty else { return }
        let isClosed = before.count + 1 < tokens.count && tokens[before.count + 1].symbol == .close
        let typedName = FormulaSource.text(next.range.lowerBound + 1..<max(caret, next.range.lowerBound + 1), of: typed)
        place = .propertyName(partial: typedName, tokens[before.count - 2].range.lowerBound..<(isClosed ? tokens[before.count + 1] : next).range.upperBound)
        return
      }
      guard next.name != nil else { return }
      let partial = FormulaSource.text(next.range.lowerBound..<caret, of: typed)
      isCalled = before.count + 1 < tokens.count && tokens[before.count + 1].symbol == .open
      if previous?.symbol == .dot {
        place = .method(partial: partial, next.range)
      } else {
        place = .word(partial: partial, next.range)
        phrases = Self.phrases(tokens, upTo: before.count, typed: typed, caret)
      }
      return
    }
    // Right behind `and` a letter would only make the word longer.
    if let previous, previous.range.upperBound == caret, FormulaSource.text(previous.range, of: typed).last?.isLetter == true { return }
    if previous?.symbol == .dot {
      place = .method(partial: "", caret..<caret)
    } else if previous.map({ $0.symbol != nil && $0.symbol != .close && $0.symbol != .closeList }) ?? true {
      place = .word(partial: "", caret..<caret)
    }
  }

  private func isOpenText(_ token: FormulaToken, _ lexer: FormulaLexer) -> Bool { token.text != nil && lexer.issue?.fault == .openText && token == lexer.tokens.last }

  /// The word at the caret with one or more of the words before it.
  private static func phrases(_ tokens: [FormulaToken], upTo last: Int, typed: String, _ caret: Int) -> [(text: String, range: Range<Int>)] {
    var first = last
    while first > 0, last - first < longestPhrase, tokens[first - 1].name != nil { first -= 1 }
    if first > 0, tokens[first - 1].symbol == .dot { first += 1 }
    guard first < last else { return [] }
    return (first..<last).map { index in
      let start = tokens[index].range.lowerBound
      return (FormulaSource.text(start..<caret, of: typed), start..<tokens[last].range.upperBound)
    }
  }

  private mutating func read(_ tokens: [FormulaToken], at index: Int) {
    switch tokens[index].symbol {
    case .open:
      var frame = Frame()
      if index > 0, let name = tokens[index - 1].name {
        frame.function = FormulaFunction(calling: name)
        if index > 1, tokens[index - 2].symbol == .dot { frame.argument = 1 }
      }
      frames.append(frame)
    case .openList: frames.append(Frame())
    case .close, .closeList: if frames.count > 1 { frames.removeLast() }
    case .comma: frames[frames.count - 1].argument += 1
    default:
      let frame = frames[frames.count - 1]
      guard frame.function == .let || frame.function == .lets, frame.argument.isMultiple(of: 2), frame.function == .lets || frame.argument == 0, let name = tokens[index].name,
        index > 0, tokens[index - 1].symbol == .open || tokens[index - 1].symbol == .comma, index + 1 < tokens.count, tokens[index + 1].symbol == .comma
      else { return }
      frames[frames.count - 1].variables.append(name)
    }
  }
}
