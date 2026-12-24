import ShadowCore

/// What an editor shows about the formula the owner is typing.
public struct FormulaCheck: Hashable, Sendable {
  /// In the order they stand in the text.
  public let issues: [FormulaIssue]
  /// What the formula gives. `unknown` when that depends on the row or the formula cannot be read.
  public let type: FormulaType
  public let references: Set<FieldKey>
  /// The form to save; nil while an issue keeps the formula from working.
  public let stored: String?
}

/// Checks a typed formula without working it out: whether it can be read, what it names, how it calls functions, whether it leads back to itself, and what is sure to
/// fail because of the kind of value it gets.
public struct FormulaChecker: Sendable {
  public let text: FormulaText
  private let property: PropertyID?
  private let fields: [FieldKey: FormulaField]
  private let graph: FormulaGraph

  /// `property` is the one the formula is for, nil while that is not made yet.
  public init(_ text: FormulaText, for property: PropertyID? = nil) {
    self.text = text
    self.property = property
    fields = Dictionary(uniqueKeysWithValues: text.fields.map { ($0.key, $0) })
    graph = FormulaGraph(fields)
  }

  public func check(_ typed: String) -> FormulaCheck {
    let formula: Formula
    let mentions: [FormulaMention]
    do {
      (formula, mentions) = try Formula.parse(typed, names: text.names)
    } catch {
      return FormulaCheck(issues: [error.issue], type: .unknown, references: Set(text.references(in: typed).map(\.key)), stored: nil)
    }
    var issues = formula.issues
    let looping = property.map { graph.leading(from: formula.references, to: .property($0)) } ?? []
    for mention in mentions {
      if looping.contains(mention.key) {
        issues.append(FormulaIssue(.loop, mention.range, in: typed))
      } else if fields[mention.key] == nil {
        issues.append(FormulaIssue(.absentProperty, mention.range, in: typed))
      }
    }
    var kinds = FormulaKinds(graph)
    let known = Dictionary(uniqueKeysWithValues: formula.references.map { ($0, kinds.kind(of: $0)) })
    var inference = FormulaInference(typed) { known[$0] ?? .unknown }
    let kind = formula.node.map { inference.kind(of: $0) } ?? .empty
    issues += inference.issues
    issues.sort { ($0.range.lowerBound, $0.range.upperBound) < ($1.range.lowerBound, $1.range.upperBound) }
    var stored: String?
    if !issues.contains(where: \.fault.isBlocking) {
      do { stored = try FormulaText.stored(typed, mentions) } catch { issues.append(error.issue) }
    }
    return FormulaCheck(issues: issues, type: kind.type, references: formula.references, stored: stored)
  }
}

/// The formulas of a database, by what they read of one another.
struct FormulaGraph {
  private let formulas: [FieldKey: Formula]
  private let kinds: [FieldKey: FormulaKind]

  init(_ fields: [FieldKey: FormulaField]) {
    kinds = fields.mapValues(\.kind)
    formulas = fields.compactMapValues { field in
      guard let source = field.formula else { return nil }
      return try? Formula.parse(source)
    }
  }

  func formula(of key: FieldKey) -> Formula? { formulas[key] }
  func kind(of key: FieldKey) -> FormulaKind { kinds[key] ?? .unknown }

  /// Those of some fields that are the target or lead to it through other formulas.
  func leading(from starts: Set<FieldKey>, to target: FieldKey) -> Set<FieldKey> {
    var readers = [FieldKey: [FieldKey]]()
    for (key, formula) in formulas where key != target { for read in formula.references { readers[read, default: []].append(key) } }
    var found: Set<FieldKey> = [target]
    var waiting = [target]
    while let key = waiting.popLast() {
      for reader in readers[key] ?? [] where found.insert(reader).inserted { waiting.append(reader) }
    }
    return found.intersection(starts)
  }
}

/// The kinds of a database's fields, a formula's own worked out from what it reads.
struct FormulaKinds {
  private let graph: FormulaGraph
  private var known = [FieldKey: FormulaKind]()

  init(_ graph: FormulaGraph) { self.graph = graph }

  /// Goes through the formulas it builds on without calling itself, since there can be any number of them. Those in a loop are of an unknown kind to one another.
  mutating func kind(of key: FieldKey) -> FormulaKind {
    var waiting = [key]
    var visited = Set<FieldKey>()
    while let next = waiting.last {
      guard known[next] == nil, let formula = graph.formula(of: next) else {
        waiting.removeLast()
        continue
      }
      if visited.insert(next).inserted {
        waiting += formula.references.filter { known[$0] == nil && !visited.contains($0) }
      } else {
        known[next] = result(of: formula)
        waiting.removeLast()
      }
    }
    return found(key)
  }

  private func found(_ key: FieldKey) -> FormulaKind { known[key] ?? (graph.formula(of: key) == nil ? graph.kind(of: key) : .unknown) }

  private func result(of formula: Formula) -> FormulaKind {
    guard formula.issues.isEmpty, let node = formula.node else { return .unknown }
    var inference = FormulaInference("") { found($0) }
    return inference.kind(of: node).asResult
  }
}
