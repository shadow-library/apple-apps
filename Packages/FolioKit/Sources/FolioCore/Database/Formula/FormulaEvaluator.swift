import Foundation

/// Works a formula out for one row. An error ends it wherever it comes up, unless the part it is in is never reached or `ifError` catches it.
struct FormulaEvaluator {
  let values: FormulaValues
  private var scope = [ComputedValue]()
  private var steps = 0

  init(_ row: FormulaRow) { values = FormulaValues(row: row) }

  static func value(of node: FormulaNode, for row: FormulaRow) -> ComputedValue {
    var evaluator = FormulaEvaluator(row)
    do {
      return evaluator.values.result(try evaluator.value(of: node))
    } catch {
      return .error(error.code)
    }
  }

  mutating func spend(_ count: Int) throws(FormulaFailure) {
    steps += count
    guard steps <= FormulaLimits.steps else { throw FormulaFailure(.tooManySteps) }
  }

  /// Going through a long text or list counts as several steps, so that no formula runs long however few parts it has.
  mutating func spend(through length: Int) throws(FormulaFailure) { try spend(length / Self.stepLength) }

  static let stepLength = 16

  /// The steps it takes to go through a value and everything in it.
  static func weight(of value: ComputedValue) -> Int {
    switch value {
    case .text(let text): text.utf8.count / stepLength
    case .options(let ids): ids.count / stepLength
    case .pages(let ids): ids.count / stepLength
    case .tags(let ids): ids.count / stepLength
    case .files(let files): files.count / stepLength
    case .list(let values): values.reduce(values.count / stepLength) { $0 + weight(of: $1) }
    case .empty, .number, .flag, .date, .error: 0
    }
  }

  mutating func value(of node: FormulaNode) throws(FormulaFailure) -> ComputedValue {
    try spend(1)
    switch node.form {
    case .literal(let value): return value
    case .property(let key): return try property(key)
    case .variable(let place): return scope[place]
    case .invalid: throw FormulaFailure(.unknownName)
    case .list(let items): return try list(try all(items))
    case .not(let node): return .flag(!(try flag(node)))
    case .negative(let node): return try negative(node)
    case .all(let nodes):
      for node in nodes where try !flag(node) { return .flag(false) }
      return .flag(true)
    case .any(let nodes):
      for node in nodes where try flag(node) { return .flag(true) }
      return .flag(false)
    case .comparison(let comparison, let first, let second): return try compare(comparison, first, second)
    case .chain(let first, let rest): return try chain(first, rest)
    case .power(let base, let exponent): return try power(base, exponent)
    case .choice(let branches, let otherwise): return try choice(branches, otherwise)
    case .bindings(let nodes, let result): return try bindings(nodes, result)
    case .call(let function, let arguments): return try call(function, arguments)
    }
  }

  mutating func all(_ nodes: [FormulaNode]) throws(FormulaFailure) -> [ComputedValue] {
    var values = [ComputedValue]()
    values.reserveCapacity(nodes.count)
    for node in nodes { values.append(try value(of: node)) }
    return values
  }

  private mutating func flag(_ node: FormulaNode) throws(FormulaFailure) -> Bool { try values.flag(try value(of: node)) }

  private mutating func property(_ key: FieldKey?) throws(FormulaFailure) -> ComputedValue {
    guard let key else { throw FormulaFailure(.absentProperty) }
    let value = values.row.value(key)
    switch value {
    case .error(let code): throw FormulaFailure(code: code)
    case .list(let items): return try list(items)
    default: return value
    }
  }

  /// Every list a formula holds passes here.
  mutating func list(_ items: [ComputedValue]) throws(FormulaFailure) -> ComputedValue {
    var size = FormulaSize()
    for item in items { try size.add(item) }
    try spend(through: size.items)
    return .list(items)
  }

  /// Every text a formula puts together passes here.
  mutating func text(_ text: String) throws(FormulaFailure) -> ComputedValue {
    let length = text.utf8.count
    guard length <= FormulaLimits.textBytes else { throw FormulaFailure(.tooLarge) }
    try spend(through: length)
    return .text(text)
  }

  private mutating func negative(_ node: FormulaNode) throws(FormulaFailure) -> ComputedValue {
    guard let number = try values.number(try value(of: node)) else { return .empty }
    return .number(-number)
  }

  private mutating func power(_ base: FormulaNode, _ exponent: FormulaNode) throws(FormulaFailure) -> ComputedValue {
    let (base, exponent) = (try values.number(try value(of: base)), try values.number(try value(of: exponent)))
    guard let base, let exponent else { return .empty }
    try spend(FormulaNumber.Effort.power)
    return .number(try FormulaNumber.power(base, exponent))
  }

  private mutating func choice(_ branches: [FormulaNode.Branch], _ otherwise: FormulaNode?) throws(FormulaFailure) -> ComputedValue {
    for branch in branches where try flag(branch.condition) { return try value(of: branch.value) }
    guard let otherwise else { return .empty }
    return try value(of: otherwise)
  }

  private mutating func bindings(_ nodes: [FormulaNode], _ result: FormulaNode) throws(FormulaFailure) -> ComputedValue {
    for node in nodes { scope.append(try value(of: node)) }
    let value = try value(of: result)
    scope.removeLast(nodes.count)
    return value
  }

  private mutating func compare(_ comparison: FormulaComparison, _ first: FormulaNode, _ second: FormulaNode) throws(FormulaFailure) -> ComputedValue {
    let (first, second) = (try value(of: first), try value(of: second))
    try spend(Self.weight(of: first) + Self.weight(of: second))
    guard comparison.isOrder else {
      guard let areEqual = values.areEqual(first, second) else { throw FormulaFailure(.notComparable) }
      return .flag(areEqual == (comparison == .equal))
    }
    guard let order = try values.order(first, second) else { return .flag(false) }
    switch comparison {
    case .greater: return .flag(order == .orderedDescending)
    case .greaterOrEqual: return .flag(order != .orderedAscending)
    case .less: return .flag(order == .orderedAscending)
    default: return .flag(order != .orderedDescending)
    }
  }

  private mutating func chain(_ first: FormulaNode, _ rest: [(term: FormulaNode.Term, operand: FormulaNode)]) throws(FormulaFailure) -> ComputedValue {
    var result = try value(of: first)
    for (term, operand) in rest { result = try combine(result, term, try value(of: operand)) }
    return result
  }

  private mutating func combine(_ first: ComputedValue, _ term: FormulaNode.Term, _ second: ComputedValue) throws(FormulaFailure) -> ComputedValue {
    if term == .add, FormulaValues.isWords(first) || FormulaValues.isWords(second) { return try text(values.words(of: first) + values.words(of: second)) }
    guard let left = try values.number(first), let right = try values.number(second) else {
      _ = try values.number(second)
      return .empty
    }
    switch term {
    case .add: return .number(try FormulaNumber.sum(left, right))
    case .subtract: return .number(try FormulaNumber.difference(left, right))
    case .multiply: return .number(try FormulaNumber.product(left, right))
    case .divide:
      try spend(FormulaNumber.Effort.division)
      return .number(try FormulaNumber.quotient(left, right))
    case .remainder:
      try spend(FormulaNumber.Effort.division)
      return .number(try FormulaNumber.remainder(left, right))
    }
  }

  private mutating func call(_ function: FormulaFunction, _ arguments: [FormulaNode]) throws(FormulaFailure) -> ComputedValue {
    switch function {
    case .if:
      if try flag(arguments[0]) { return try value(of: arguments[1]) }
      return arguments.count > 2 ? try value(of: arguments[2]) : .empty
    case .ifs: return try firstMet(arguments)
    case .ifError: return try catching(arguments[0], otherwise: arguments[1])
    case _ where function.visitsItems && arguments.count > 1: return try visit(function, try value(of: arguments[0]), arguments[1])
    default:
      let arguments = try all(arguments)
      if !Self.takesOneStep(function, on: arguments.first) { try spend(arguments.reduce(0) { $0 + Self.weight(of: $1) }) }
      return try result(of: function, arguments)
    }
  }

  /// Taking one item out of a list costs the same whatever the list holds, so that a formula can do it for each of many items.
  private static func takesOneStep(_ function: FormulaFunction, on first: ComputedValue?) -> Bool {
    guard case .list = first else { return false }
    return [.at, .first, .last, .length, .empty].contains(function)
  }

  private mutating func firstMet(_ arguments: [FormulaNode]) throws(FormulaFailure) -> ComputedValue {
    for index in stride(from: 0, to: arguments.count - 1, by: 2) where try flag(arguments[index]) { return try value(of: arguments[index + 1]) }
    return arguments.count.isMultiple(of: 2) ? .empty : try value(of: arguments[arguments.count - 1])
  }

  private mutating func catching(_ node: FormulaNode, otherwise: FormulaNode) throws(FormulaFailure) -> ComputedValue {
    let outer = scope.count
    do {
      return try value(of: node)
    } catch {
      scope.removeLast(scope.count - outer)
      return try value(of: otherwise)
    }
  }

  /// Works something out for each item, which the innermost two variables name with its place.
  private mutating func visit(_ function: FormulaFunction, _ list: ComputedValue, _ body: FormulaNode) throws(FormulaFailure) -> ComputedValue {
    let items = try values.list(list)
    var results = [ComputedValue]()
    for (index, item) in items.enumerated() {
      scope += [item, .number(Decimal(index))]
      let result = try value(of: body)
      scope.removeLast(2)
      switch function {
      case .map, .sort: results.append(result)
      default:
        guard try values.flag(result) else {
          if function == .every { return .flag(false) }
          continue
        }
        if function == .some { return .flag(true) }
        if function == .find { return item }
        results.append(item)
      }
    }
    switch function {
    case .some: return .flag(false)
    case .every: return .flag(true)
    case .find: return .empty
    case .count: return .number(Decimal(results.count))
    case .sort: return try self.list(try sorted(items, by: results))
    default: return try self.list(results)
    }
  }
}
