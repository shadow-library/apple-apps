import ShadowCore

/// How a formula names properties: by id as it is stored, by name as the owner types it.
struct FormulaNames: Sendable {
  enum Match: Hashable, Sendable {
    case field(FieldKey)
    /// Stored by something that knew other names; every row gets an error.
    case unreadable
    case absent
    case ambiguous
  }

  /// What `prop("…")` names.
  let quoted: @Sendable (String) -> Match
  /// What a word outside a text names, where that is allowed.
  let bare: (@Sendable (String) -> Match)?

  static let stored = FormulaNames(quoted: { FieldKey($0).map { .field($0) } ?? .unreadable }, bare: nil)
}

/// A property's name in a formula, and the part of the text that has to change when it is named another way.
struct FormulaMention: Hashable, Sendable {
  let key: FieldKey
  /// The whole `prop("…")`, or the bare name.
  let range: Range<Int>
  /// The text literal in `prop("…")`; nil for a bare name.
  let literal: Range<Int>?
}

/// Reads a formula from the lowest precedence up: `? :`, `or`, `and`, `not`, comparisons, `+ -`, `* / %`, unary `-`, `^`, then calls and methods.
struct FormulaParser {
  private(set) var issues = [FormulaIssue]()
  private(set) var mentions = [FormulaMention]()

  private let source: String
  private let tokens: [FormulaToken]
  private let names: FormulaNames
  private var position = 0
  private var nesting = 0
  private var scope = [String]()

  private static let itemNames = ["current", "index"]
  private static let longestBareName = 8

  /// Nil for a formula that says nothing.
  static func read(_ source: String, names: FormulaNames) throws(FormulaSyntaxError) -> (node: FormulaNode?, issues: [FormulaIssue], mentions: [FormulaMention]) {
    let lexer = FormulaLexer(source)
    if let issue = lexer.issue { throw FormulaSyntaxError(issue: issue) }
    guard !lexer.tokens.isEmpty else { return (nil, [], []) }
    var parser = FormulaParser(source, lexer.tokens, names)
    let node = try parser.expression()
    if parser.token != nil { throw parser.unexpected() }
    return (node, parser.issues, parser.mentions)
  }

  private init(_ source: String, _ tokens: [FormulaToken], _ names: FormulaNames) {
    self.source = source
    self.tokens = tokens
    self.names = names
  }

  private var token: FormulaToken? { position < tokens.count ? tokens[position] : nil }
  private var last: Int { position == 0 ? 0 : tokens[position - 1].range.upperBound }
  private var start: Int { position < tokens.count ? tokens[position].range.lowerBound : last }

  private func isNext(_ symbol: FormulaSymbol, after distance: Int = 0) -> Bool {
    position + distance < tokens.count && tokens[position + distance].symbol == symbol
  }

  private mutating func take(_ symbol: FormulaSymbol) -> Bool {
    guard isNext(symbol) else { return false }
    position += 1
    return true
  }

  private mutating func expect(_ symbol: FormulaSymbol) throws(FormulaSyntaxError) { guard take(symbol) else { throw unexpected() } }

  private func fault(_ fault: FormulaFault, _ range: Range<Int>) -> FormulaSyntaxError { FormulaSyntaxError(issue: FormulaIssue(fault, range, in: source)) }

  private func unexpected(_ other: FormulaFault = .unexpectedToken) -> FormulaSyntaxError {
    guard let token else { return fault(.unexpectedEnd, source.utf16.count..<source.utf16.count) }
    return fault(other, token.range)
  }

  private mutating func note(_ fault: FormulaFault, _ range: Range<Int>) { issues.append(FormulaIssue(fault, range, in: source)) }

  private func node(_ form: FormulaNode.Form, from start: Int) throws(FormulaSyntaxError) -> FormulaNode {
    let node = FormulaNode(form, start..<last)
    guard node.depth <= FormulaLimits.depth else { throw fault(.tooDeep, node.range) }
    return node
  }

  /// Every way into a deeper part passes here. What reads the parts around it is kept in functions of its own, so that a formula as deep as this allows is read on
  /// the small stack of a worker thread, in a build without optimization too.
  private mutating func enter() throws(FormulaSyntaxError) {
    guard nesting < FormulaLimits.depth else { throw unexpected(.tooDeep) }
    nesting += 1
  }

  private mutating func expression() throws(FormulaSyntaxError) -> FormulaNode {
    try enter()
    let start = start
    var node = try binary(.or)
    if isNext(.question) { node = try choice(node, from: start) }
    nesting -= 1
    return node
  }

  private mutating func choice(_ first: FormulaNode, from start: Int) throws(FormulaSyntaxError) -> FormulaNode {
    var condition = first
    var branches = [FormulaNode.Branch]()
    while take(.question) {
      let value = try expression()
      try expect(.colon)
      branches.append(FormulaNode.Branch(condition: condition, value: value))
      condition = try binary(.or)
    }
    return try node(.choice(branches, otherwise: condition), from: start)
  }

  private enum Level: Int {
    case or
    case and
    case comparison
    case sum
    case product

    init?(_ symbol: FormulaSymbol) {
      switch symbol {
      case .or: self = .or
      case .and: self = .and
      case .equal, .notEqual, .greater, .greaterOrEqual, .less, .lessOrEqual: self = .comparison
      case .plus, .minus: self = .sum
      case .times, .divide, .percent: self = .product
      default: return nil
      }
    }
  }

  private var level: Level? { position < tokens.count ? tokens[position].symbol.flatMap(Level.init) : nil }

  /// Operators of one level that follow one another, still without their last operand.
  private struct Row {
    let level: Level
    let start: Int
    var operands: [FormulaNode]
    var symbols: [FormulaSymbol]
  }

  /// Rows wait on a list, not in calls, so that only what is in brackets takes from the stack.
  private mutating func binary(_ lowest: Level) throws(FormulaSyntaxError) -> FormulaNode {
    var rows = [Row]()
    while true {
      let start = start
      if let whole = try close(&rows, with: try operand(), from: start, lowest) { return whole }
    }
  }

  /// Ends the rows that the next operator binds less than, the tightest first, each being an operand of the one before it, and has that operator wait for its own
  /// operand. Without another operator it returns the whole.
  private mutating func close(_ rows: inout [Row], with operand: FormulaNode, from start: Int, _ lowest: Level) throws(FormulaSyntaxError) -> FormulaNode? {
    let next = level.flatMap { $0.rawValue >= lowest.rawValue ? $0 : nil }
    var (operand, start) = (operand, start)
    while let row = rows.last, next.map({ $0.rawValue < row.level.rawValue }) ?? true {
      rows.removeLast()
      (operand, start) = (try joined(row.operands + [operand], by: row.symbols, of: row.level, from: row.start), row.start)
    }
    guard let next, let symbol = tokens[position].symbol else { return operand }
    if rows.last?.level == next {
      if next == .comparison { throw unexpected(.chainedComparison) }
      rows[rows.count - 1].operands.append(operand)
      rows[rows.count - 1].symbols.append(symbol)
    } else {
      rows.append(Row(level: next, start: start, operands: [operand], symbols: [symbol]))
    }
    position += 1
    return nil
  }

  private func joined(_ operands: [FormulaNode], by symbols: [FormulaSymbol], of level: Level, from start: Int) throws(FormulaSyntaxError) -> FormulaNode {
    switch level {
    case .or: return try node(.any(operands), from: start)
    case .and: return try node(.all(operands), from: start)
    case .comparison:
      guard let comparison = symbols.first.flatMap(FormulaComparison.init) else { return operands[0] }
      return try node(.comparison(comparison, operands[0], operands[1]), from: start)
    case .sum, .product:
      let rest = zip(symbols, operands.dropFirst()).map { (term: Self.term($0), operand: $1) }
      return try node(.chain(operands[0], rest), from: start)
    }
  }

  private static func term(_ symbol: FormulaSymbol) -> FormulaNode.Term {
    switch symbol {
    case .minus: .subtract
    case .times: .multiply
    case .divide: .divide
    case .percent: .remainder
    default: .add
    }
  }

  /// `not` takes the whole comparison after it, and a minus sign takes the power after it: `not a > b` is `not (a > b)`, and `-2 ^ 2` is -4.
  private mutating func operand() throws(FormulaSyntaxError) -> FormulaNode {
    if isNext(.not) || isNext(.minus) { return try prefixed() }
    let start = start
    let value = try primary()
    return isNext(.dot) || isNext(.power) ? try followed(value, from: start) : value
  }

  private mutating func followed(_ first: FormulaNode, from start: Int) throws(FormulaSyntaxError) -> FormulaNode {
    let value = isNext(.dot) ? try methods(of: first, from: start) : first
    return isNext(.power) ? try power(of: value, from: start) : value
  }

  private mutating func prefixed() throws(FormulaSyntaxError) -> FormulaNode {
    try enter()
    let start = start
    let isNot = isNext(.not)
    position += 1
    let value = isNot ? try binary(.comparison) : try operand()
    nesting -= 1
    return try node(isNot ? .not(value) : .negative(value), from: start)
  }

  private mutating func power(of base: FormulaNode, from start: Int) throws(FormulaSyntaxError) -> FormulaNode {
    try enter()
    position += 1
    let exponent = try operand()
    nesting -= 1
    return try node(.power(base, exponent), from: start)
  }

  private mutating func methods(of receiver: FormulaNode, from start: Int) throws(FormulaSyntaxError) -> FormulaNode {
    var receiver = receiver
    while take(.dot) {
      guard let token, let name = token.name else { throw unexpected() }
      position += 1
      try expect(.open)
      let function = FormulaFunction(calling: name).flatMap { $0.isMethod || $0.signature.parameters.isEmpty ? $0 : nil }
      let arguments = try arguments(of: function, after: [receiver])
      receiver = try call(function, arguments, named: token.range, from: start)
    }
    return receiver
  }

  private mutating func primary() throws(FormulaSyntaxError) -> FormulaNode {
    if isNext(.open) { return try bracketed() }
    if isNext(.openList) { return try list() }
    return isCall ? try called() : try single()
  }

  private var isCall: Bool { position < tokens.count && tokens[position].name != nil && isNext(.open, after: 1) }

  private mutating func single() throws(FormulaSyntaxError) -> FormulaNode { token?.name == nil ? try literal() : named() }

  private mutating func bracketed() throws(FormulaSyntaxError) -> FormulaNode {
    position += 1
    let value = try expression()
    try expect(.close)
    return value
  }

  private mutating func list() throws(FormulaSyntaxError) -> FormulaNode {
    let start = start
    position += 1
    let items = try items(until: .closeList)
    return try node(.list(items), from: start)
  }

  private mutating func literal() throws(FormulaSyntaxError) -> FormulaNode {
    guard let token else { throw unexpected() }
    switch token.content {
    case .number(let number):
      position += 1
      return FormulaNode(.literal(.number(number)), token.range)
    case .text(let text):
      position += 1
      return FormulaNode(.literal(.text(text)), token.range)
    case .name, .symbol: throw unexpected()
    }
  }

  private mutating func items(until end: FormulaSymbol) throws(FormulaSyntaxError) -> [FormulaNode] {
    var items = [FormulaNode]()
    if take(end) { return items }
    repeat { items.append(try expression()) } while take(.comma)
    try expect(end)
    return items
  }

  private mutating func called() throws(FormulaSyntaxError) -> FormulaNode {
    let range = tokens[position].range
    let function = tokens[position].name.flatMap(FormulaFunction.init(calling:))
    position += 2
    switch function {
    case .prop: return try property(from: range.lowerBound)
    case .let: return try bindings(atMost: 1, named: range)
    case .lets: return try bindings(atMost: .max, named: range)
    default: return try call(function, try arguments(of: function, after: []), named: range, from: range.lowerBound)
    }
  }

  private mutating func named() -> FormulaNode {
    let range = tokens[position].range
    let name = tokens[position].name ?? ""
    if let constant = FormulaConstant(naming: name) {
      position += 1
      return FormulaNode(.literal(constant.value), range)
    }
    if let place = scope.lastIndex(of: name) {
      position += 1
      return FormulaNode(.variable(place), range)
    }
    return bareName(from: range.lowerBound)
  }

  private mutating func call(_ function: FormulaFunction?, _ arguments: [FormulaNode], named range: Range<Int>, from start: Int) throws(FormulaSyntaxError) -> FormulaNode {
    guard let function else {
      note(.unknownFunction, range)
      return try node(.invalid, from: start)
    }
    guard function.signature.argumentCount.contains(arguments.count) else {
      note(.wrongArgumentCount, range)
      return try node(.invalid, from: start)
    }
    return try node(.call(function, arguments), from: start)
  }

  /// The arguments up to the closing bracket. In a function that visits items, those after the list can name the item.
  private mutating func arguments(of function: FormulaFunction?, after given: [FormulaNode]) throws(FormulaSyntaxError) -> [FormulaNode] {
    var arguments = given
    if take(.close) { return arguments }
    let visitsItems = function?.visitsItems ?? true
    let outer = scope.count
    defer { scope.removeLast(scope.count - outer) }
    repeat {
      if visitsItems, !arguments.isEmpty, scope.count == outer { scope += Self.itemNames }
      arguments.append(try expression())
    } while take(.comma)
    try expect(.close)
    return arguments
  }

  private mutating func property(from start: Int) throws(FormulaSyntaxError) -> FormulaNode {
    guard let token, let name = token.text else { throw unexpected(.expectsPropertyName) }
    position += 1
    try expect(.close)
    let range = start..<last
    return FormulaNode(.property(resolve(names.quoted(name), named: name, range, literal: token.range)), range)
  }

  private mutating func resolve(_ match: FormulaNames.Match, named name: String, _ range: Range<Int>, literal: Range<Int>?) -> FieldKey? {
    switch match {
    case .field(let key):
      mentions.append(FormulaMention(key: key, range: range, literal: literal))
      return key
    case .unreadable: break
    case .absent: note(literal == nil ? .unknownName : .unknownProperty, literal ?? range)
    case .ambiguous: note(.ambiguousProperty, literal ?? range)
    }
    return nil
  }

  /// The longest run of words that names a property, so that `Due date` needs no quotes. Words that mean something else are never part of one.
  private mutating func bareName(from start: Int) -> FormulaNode {
    let first = position
    var end = first
    while end < tokens.count, end - first < Self.longestBareName, isWord(tokens[end], isFirst: end == first) { end += 1 }
    if let bare = names.bare {
      for candidate in stride(from: end, to: first, by: -1) where candidate == tokens.count || tokens[candidate].symbol != .open {
        let range = start..<tokens[candidate - 1].range.upperBound
        let name = FormulaSource.text(range, of: source)
        let match = bare(name)
        guard match != .absent else { continue }
        position = candidate
        return FormulaNode(.property(resolve(match, named: name, range, literal: nil)), range)
      }
    }
    position = first + 1
    note(.unknownName, tokens[first].range)
    return FormulaNode(.invalid, tokens[first].range)
  }

  private func isWord(_ token: FormulaToken, isFirst: Bool) -> Bool {
    if case .number = token.content { return !isFirst }
    return token.name != nil
  }

  private mutating func bindings(atMost limit: Int, named range: Range<Int>) throws(FormulaSyntaxError) -> FormulaNode {
    let outer = scope.count
    defer { scope.removeLast(scope.count - outer) }
    var values = [FormulaNode]()
    while values.count < limit, let name = try variableName() { values.append(try bound(to: name)) }
    guard !values.isEmpty else { throw unexpected(.expectsName) }
    let result = try expression()
    return try finished(values, result, named: range)
  }

  private mutating func bound(to name: String) throws(FormulaSyntaxError) -> FormulaNode {
    let value = try expression()
    try expect(.comma)
    scope.append(name)
    return value
  }

  private mutating func finished(_ values: [FormulaNode], _ result: FormulaNode, named range: Range<Int>) throws(FormulaSyntaxError) -> FormulaNode {
    try finish(range)
    return try node(.bindings(values, result: result), from: range.lowerBound)
  }

  /// A name with a comma behind it; without one it is the result.
  private mutating func variableName() throws(FormulaSyntaxError) -> String? {
    guard let name = token?.name, isNext(.comma, after: 1) else { return nil }
    guard FormulaConstant(naming: name) == nil else { throw unexpected(.expectsName) }
    position += 2
    return name
  }

  /// Closes a call that has all its arguments, noting any more there are.
  private mutating func finish(_ name: Range<Int>) throws(FormulaSyntaxError) {
    if isNext(.comma) {
      note(.wrongArgumentCount, name)
      while take(.comma) { _ = try expression() }
    }
    try expect(.close)
  }
}

/// The words with a fixed meaning, in any case.
enum FormulaConstant: String, CaseIterable {
  case yes = "true"
  case no = "false"
  case empty

  init?(naming name: String) { self.init(rawValue: name.lowercased()) }

  var value: ComputedValue {
    switch self {
    case .yes: .flag(true)
    case .no: .flag(false)
    case .empty: .empty
    }
  }
}
