import Foundation

enum FormulaComparison: Hashable, Sendable {
  case equal
  case notEqual
  case greater
  case greaterOrEqual
  case less
  case lessOrEqual

  var isOrder: Bool { self != .equal && self != .notEqual }

  init?(_ symbol: FormulaSymbol) {
    switch symbol {
    case .equal: self = .equal
    case .notEqual: self = .notEqual
    case .greater: self = .greater
    case .greaterOrEqual: self = .greaterOrEqual
    case .less: self = .less
    case .lessOrEqual: self = .lessOrEqual
    default: return nil
    }
  }
}

/// A part of a formula. Operators of one level in a row are one node, so that a long sum is as flat as it reads.
struct FormulaNode: Sendable {
  enum Term: Sendable {
    case add
    case subtract
    case multiply
    case divide
    case remainder
  }

  struct Branch: Sendable {
    let condition: FormulaNode
    let value: FormulaNode
  }

  indirect enum Form: Sendable {
    case literal(ComputedValue)
    /// Nil names no property any build could know.
    case property(FieldKey?)
    /// The place of a variable among those in scope.
    case variable(Int)
    /// Has an issue that keeps the formula from being worked out.
    case invalid
    case list([FormulaNode])
    case not(FormulaNode)
    case negative(FormulaNode)
    case all([FormulaNode])
    case any([FormulaNode])
    case comparison(FormulaComparison, FormulaNode, FormulaNode)
    /// Sums and differences, or products, quotients and remainders, worked out from the left.
    case chain(FormulaNode, [(term: Term, operand: FormulaNode)])
    case power(FormulaNode, FormulaNode)
    case choice([Branch], otherwise: FormulaNode?)
    case call(FormulaFunction, [FormulaNode])
    /// Each value can use the ones before it.
    case bindings([FormulaNode], result: FormulaNode)
  }

  let form: Form
  /// UTF-16 offsets into the source.
  let range: Range<Int>
  let depth: Int

  init(_ form: Form, _ range: Range<Int>) {
    self.form = form
    self.range = range
    depth = 1 + (Self.children(of: form).map(\.depth).max() ?? 0)
  }

  private static func children(of form: Form) -> [FormulaNode] {
    switch form {
    case .literal, .property, .variable, .invalid: []
    case .list(let nodes), .all(let nodes), .any(let nodes), .call(_, let nodes): nodes
    case .not(let node), .negative(let node): [node]
    case .comparison(_, let first, let second), .power(let first, let second): [first, second]
    case .chain(let first, let rest): [first] + rest.map(\.operand)
    case .choice(let branches, let otherwise): branches.flatMap { [$0.condition, $0.value] } + (otherwise.map { [$0] } ?? [])
    case .bindings(let values, let result): values + [result]
    }
  }
}
