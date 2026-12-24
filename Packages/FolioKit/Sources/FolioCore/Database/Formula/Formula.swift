import ShadowCore

/// A formula in the form it is stored in, which names properties by id: `prop("<id>")`, `prop("title")`, `prop("created")`, `prop("edited")` and `prop("tags")`.
public struct Formula: CompiledFormula {
  /// The fields it reads, those in parts no row reaches included.
  public let references: Set<FieldKey>
  /// Names and functions this build does not know, and calls with the wrong number of arguments. Any of them gives every row an error.
  public let issues: [FormulaIssue]

  let node: FormulaNode?

  /// A formula that says nothing is one, and gives empty values.
  public static func parse(_ source: String) throws(FormulaSyntaxError) -> Formula { try parse(source, names: .stored).formula }

  static func parse(_ source: String, names: FormulaNames) throws(FormulaSyntaxError) -> (formula: Formula, mentions: [FormulaMention]) {
    let (node, issues, mentions) = try FormulaParser.read(source, names: names)
    return (Formula(references: Set(mentions.map(\.key)), issues: issues, node: node), mentions)
  }

  public func value(for row: FormulaRow) -> ComputedValue {
    if let issue = issues.first { return .error(issue.fault.rawValue) }
    return node.map { FormulaEvaluator.value(of: $0, for: row) } ?? .empty
  }
}

/// Compiles formulas for the database, which is given `FormulaEngine.compile` as its `FormulaCompiler`.
public enum FormulaEngine {
  @Sendable public static func compile(_ source: String) -> any CompiledFormula {
    do {
      return try Formula.parse(source)
    } catch {
      return UnreadableFormula(error: error)
    }
  }
}

private struct UnreadableFormula: CompiledFormula {
  let error: FormulaSyntaxError

  var references: Set<FieldKey> { [] }

  func value(for row: FormulaRow) -> ComputedValue { .error(error.code) }
}
