/// What a part of a formula gives, as precisely as its functions need: options are text and a list at once, and a list knows its items.
indirect enum FormulaKind: Hashable, Sendable {
  case unknown
  case empty
  case number
  case text
  case flag
  case date
  case options
  /// Text on one row and options on another, as in `if(done, status, "Open")`.
  case textOrOptions
  case pages
  case tags
  case files
  case list(FormulaKind)
  /// An empty text or the other kind, as in `if(done, "", price)`. An empty text is as good as empty except in a sum, which it turns into text.
  case blankOr(FormulaKind)

  init(_ type: PropertyType?, config: PropertyConfig) {
    switch type {
    case .text, .url, .email, .phone: self = .text
    case .number: self = .number
    case .select, .multiSelect, .status: self = .options
    case .date, .createdTime, .editedTime: self = .date
    case .checkbox: self = .flag
    case .files: self = .files
    case .relation: self = .pages
    case .rollup: self = FormulaKind(config.rollupFunction)
    case .formula, nil: self = .unknown
    }
  }

  private init(_ rollup: RollupFunction) {
    switch rollup {
    case .showAll, .showUnique: self = .list(.unknown)
    case .countAll, .countValues, .countUnique, .countEmpty, .percentEmpty, .percentFilled, .percentChecked, .sum, .average, .median, .range: self = .number
    case .earliest, .latest: self = .date
    case .minimum, .maximum: self = .unknown
    }
  }

  init(_ value: ComputedValue) {
    switch value {
    case .number: self = .number
    case .text(let text): self = text.isEmpty ? .blankOr(.empty) : .text
    case .flag: self = .flag
    default: self = .empty
    }
  }

  /// What the whole formula gives, whose options become text.
  var type: FormulaType {
    switch self {
    case .number: .number
    case .text, .options, .textOrOptions: .text
    case .flag: .flag
    case .date: .date
    case .pages, .tags, .files, .list: .list
    case .blankOr(let kind): kind.type
    case .unknown, .empty: .unknown
    }
  }

  /// The kind the value has as another formula reads it.
  var asResult: FormulaKind {
    switch self {
    case .options, .textOrOptions: .text
    case .list(let item): .list(item.asResult)
    case .blankOr(let kind): kind.asResult
    default: self
    }
  }

  /// Whether it can be empty or anything at all, so that no use of it is sure to be wrong.
  var isOpen: Bool {
    switch self {
    case .unknown, .empty, .blankOr: true
    default: false
    }
  }

  var isAlwaysEmpty: Bool { self == .empty || self == .blankOr(.empty) }

  /// Whether adding it is sure to join text; nil when that depends on the row.
  var joins: Bool? {
    switch self {
    case .text, .options, .textOrOptions, .pages, .tags, .files, .blankOr(.empty): true
    case .unknown, .blankOr: nil
    case .empty, .number, .flag, .date, .list: false
    }
  }

  var isWords: Bool {
    switch self {
    case .text, .options, .textOrOptions, .pages, .tags, .files: true
    default: false
    }
  }

  /// The kind of one item; nil for a value that holds one thing.
  var item: FormulaKind? {
    switch self {
    case .list(let item): item
    case .options, .pages, .tags, .files: self
    case .blankOr(let kind): kind.item ?? .unknown
    case .unknown, .empty, .textOrOptions: .unknown
    case .number, .text, .flag, .date: nil
    }
  }

  /// The kind of a value that is one or the other.
  func or(_ other: FormulaKind) -> FormulaKind {
    if self == other || other == .empty { return self }
    if self == .empty { return other }
    switch (self, other) {
    case (.blankOr(let first), .blankOr(let second)): return first.or(second).orBlank
    case (.blankOr(let first), let second), (let first, .blankOr(let second)): return first.or(second).orBlank
    case (.list(let first), .list(let second)): return .list(first.or(second))
    case (.text, .options), (.options, .text), (.textOrOptions, .text), (.textOrOptions, .options), (.text, .textOrOptions), (.options, .textOrOptions): return .textOrOptions
    default: return .unknown
    }
  }

  private var orBlank: FormulaKind { isWords || self == .unknown ? self : .blankOr(self) }
}

/// Finds what is sure to go wrong before a formula is worked out for any row. What depends on the row passes.
struct FormulaInference {
  private(set) var issues = [FormulaIssue]()

  private let source: String
  private let field: (FieldKey) -> FormulaKind
  private var scope = [FormulaKind]()

  init(_ source: String, field: @escaping (FieldKey) -> FormulaKind) {
    self.source = source
    self.field = field
  }

  private mutating func note(_ fault: FormulaFault, _ node: FormulaNode) { issues.append(FormulaIssue(fault, node.range, in: source)) }

  mutating func kind(of node: FormulaNode) -> FormulaKind {
    switch node.form {
    case .literal(let value): return FormulaKind(value)
    case .property(let key): return key.map(field) ?? .unknown
    case .variable(let place): return scope[place]
    case .invalid: return .unknown
    case .list(let nodes): return .list(merged(nodes))
    case .not(let node): return demand(.flag, node, gives: .flag)
    case .negative(let node): return demand(.number, node, gives: .number)
    case .all(let nodes), .any(let nodes):
      for node in nodes { _ = demand(.flag, node, gives: .flag) }
      return .flag
    case .comparison(let comparison, let first, let second): return compare(comparison, first, second, node)
    case .chain(let first, let rest): return chain(first, rest)
    case .power(let base, let exponent):
      _ = demand(.number, base, gives: .number)
      return demand(.number, exponent, gives: .number)
    case .choice(let branches, let otherwise): return choice(branches, otherwise)
    case .bindings(let values, let result):
      for value in values { scope.append(kind(of: value)) }
      let kind = kind(of: result)
      scope.removeLast(values.count)
      return kind
    case .call(let function, let arguments): return call(function, arguments)
    }
  }

  private mutating func merged(_ nodes: [FormulaNode]) -> FormulaKind {
    var kind = FormulaKind.empty
    for node in nodes { kind = kind.or(self.kind(of: node)) }
    return kind
  }

  private mutating func choice(_ branches: [FormulaNode.Branch], _ otherwise: FormulaNode?) -> FormulaKind {
    var result = FormulaKind.empty
    for branch in branches {
      _ = demand(.flag, branch.condition, gives: .flag)
      result = result.or(kind(of: branch.value))
    }
    return otherwise.map { result.or(kind(of: $0)) } ?? result
  }

  private mutating func demand(_ parameter: FormulaParameter.Kind, _ node: FormulaNode, gives result: FormulaKind) -> FormulaKind {
    if let fault = Self.fault(of: kind(of: node), for: parameter) { note(fault, node) }
    return result
  }

  private mutating func compare(_ comparison: FormulaComparison, _ first: FormulaNode, _ second: FormulaNode, _ node: FormulaNode) -> FormulaKind {
    if !Self.canCompare(kind(of: first), kind(of: second), inOrder: comparison.isOrder) { note(.notComparable, node) }
    return .flag
  }

  private static func canCompare(_ first: FormulaKind, _ second: FormulaKind, inOrder: Bool) -> Bool {
    if first.isOpen || second.isOpen { return true }
    if first.isWords, second.isWords { return true }
    if first == second { return !inOrder || first == .number || first == .date }
    return !inOrder && first.item != nil && second.item != nil
  }

  private mutating func chain(_ first: FormulaNode, _ rest: [(term: FormulaNode.Term, operand: FormulaNode)]) -> FormulaKind {
    var (result, node) = (kind(of: first), first)
    for (term, operand) in rest {
      let other = kind(of: operand)
      if term == .add, result.joins == true || other.joins == true {
        result = .text
      } else {
        let isSure = term != .add || (result.joins == false && other.joins == false)
        if isSure, let fault = Self.fault(of: result, for: .number) { note(fault, node) }
        if isSure, let fault = Self.fault(of: other, for: .number) { note(fault, operand) }
        result = isSure ? .number : .unknown
      }
      node = operand
    }
    return result
  }

  private mutating func call(_ function: FormulaFunction, _ arguments: [FormulaNode]) -> FormulaKind {
    let signature = function.signature
    var kinds = [FormulaKind]()
    for (index, argument) in arguments.enumerated() {
      let visits = function.visitsItems && index > 0
      if visits { scope += [kinds[0].item ?? .unknown, .number] }
      let kind = kind(of: argument)
      if visits { scope.removeLast(2) }
      kinds.append(kind)
      let isLast = index == arguments.count - 1
      let parameter = function == .ifs && isLast && index.isMultiple(of: 2) ? .any : signature.parameter(at: index)?.kind ?? .any
      if let fault = Self.fault(of: kind, for: parameter) ?? unitFault(argument, kind, for: parameter) { note(fault, argument) }
    }
    return result(of: function, kinds)
  }

  private func unitFault(_ argument: FormulaNode, _ kind: FormulaKind, for parameter: FormulaParameter.Kind) -> FormulaFault? {
    guard parameter == .unit else { return nil }
    if case .literal(.text(let text)) = argument.form { return FormulaUnit(naming: text) == nil ? .unknownUnit : nil }
    return kind.isAlwaysEmpty ? .unknownUnit : nil
  }

  private func result(of function: FormulaFunction, _ arguments: [FormulaKind]) -> FormulaKind {
    let first = arguments.first ?? .unknown
    let item = first.item ?? .unknown
    switch function {
    case .if: return arguments.count > 2 ? arguments[1].or(arguments[2]) : arguments[1]
    case .ifs:
      let values = arguments.indices.filter { !$0.isMultiple(of: 2) || $0 == arguments.count - 1 }
      return values.reduce(FormulaKind.empty) { $0.or(arguments[$1]) }
    case .ifError: return first.or(arguments[1])
    case .min, .max:
      let kinds = arguments.map { kind in if case .list(let item) = kind { item } else { kind } }
      let kind = kinds.reduce(FormulaKind.empty) { $0.or($1) }.asResult
      return kind == .number || kind == .date ? kind : .unknown
    case .first, .last, .at, .find: return item
    case .filter, .slice, .sort, .reverse, .unique: return .list(item)
    case .map: return .list(arguments[1])
    case .concat: return .list(arguments.reduce(FormulaKind.empty) { $0.or($1.item ?? .unknown) })
    case .flat: return .list(item.item ?? item)
    case .split, .match: return .list(.text)
    default:
      switch function.signature.result {
      case .number: return .number
      case .text: return .text
      case .date: return .date
      case .flag: return .flag
      case .list: return .list(.unknown)
      case .unknown: return .unknown
      }
    }
  }

  /// What the evaluator would say to a value of a kind; nil when it can be right.
  private static func fault(of kind: FormulaKind, for parameter: FormulaParameter.Kind) -> FormulaFault? {
    if kind.isOpen { return nil }
    switch parameter {
    case .any, .eachItem, .variableName, .propertyName: return nil
    case .text, .pattern, .unit: return kind.isWords ? nil : .expectsText
    case .number, .wholeNumber: return kind == .number ? nil : .expectsNumber
    case .numberSource: return kind == .number || kind == .flag || kind.isWords ? nil : .expectsText
    case .numbers: return isMade(kind, of: [.number]) ? nil : .expectsNumber
    case .numbersOrDates: return isMade(kind, of: [.number, .date]) ? nil : .expectsNumber
    case .flag, .eachItemFlag: return kind == .flag ? nil : .expectsFlag
    case .date: return kind == .date ? nil : .expectsDate
    case .list: return kind.item == nil ? .expectsList : nil
    case .textOrList: return kind.isWords || kind.item != nil ? nil : .expectsText
    case .named: return kind.isWords && kind != .text ? nil : .expectsPage
    case .page: return kind == .pages ? nil : .expectsPage
    }
  }

  private static func isMade(_ kind: FormulaKind, of kinds: Set<FormulaKind>) -> Bool {
    if case .list(let item) = kind { return item.isOpen || isMade(item, of: kinds) }
    return kinds.contains(kind)
  }
}
