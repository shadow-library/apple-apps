import Foundation
import ShadowCore

/// A view's filter with everything looked up once: the days counted from today, the words folded, the choices that still exist.
///
/// A condition that cannot be asked is left out as if it were not there: one still without an operand, one on a property that is gone, one of a newer build, and one
/// whose operand does not fit, such as a number for a date or only options that were deleted. It neither hides every row nor, inside "any", lets every row through.
struct PreparedFilter {
  private indirect enum Node {
    case test(FieldKey, (ComputedValue) -> Bool)
    case all([Node])
    case any([Node])
  }

  private let root: Node?
  let fields: Set<FieldKey>

  /// `shape` gives the shape of a field, or nil when the field is gone.
  init(_ filter: FilterNode?, context: DatabaseContext, names: ValueNames, shape: (FieldKey) -> ValueShape?) {
    let root = filter.flatMap { Self.prepare($0, context, names, shape) }
    self.root = root
    fields = root.map(Self.fields(of:)) ?? []
  }

  func passes(_ value: (FieldKey) -> ComputedValue) -> Bool { root.map { Self.passes($0, value) } ?? true }

  private static func passes(_ node: Node, _ value: (FieldKey) -> ComputedValue) -> Bool {
    switch node {
    case .test(let field, let test): test(value(field))
    case .all(let nodes): nodes.allSatisfy { passes($0, value) }
    case .any(let nodes): nodes.contains { passes($0, value) }
    }
  }

  private static func fields(of node: Node) -> Set<FieldKey> {
    switch node {
    case .test(let field, _): [field]
    case .all(let nodes), .any(let nodes): nodes.reduce(into: []) { $0.formUnion(fields(of: $1)) }
    }
  }

  private static func prepare(_ node: FilterNode, _ context: DatabaseContext, _ names: ValueNames, _ shape: (FieldKey) -> ValueShape?) -> Node? {
    switch node {
    case .all(let nodes):
      let prepared = nodes.compactMap { prepare($0, context, names, shape) }
      return prepared.isEmpty ? nil : .all(prepared)
    case .any(let nodes):
      let prepared = nodes.compactMap { prepare($0, context, names, shape) }
      return prepared.isEmpty ? nil : .any(prepared)
    case .condition(let condition):
      guard let shape = shape(condition.field), let test = test(condition.comparison, condition.operand, on: shape, context, names) else { return nil }
      return .test(condition.field, test)
    case .unknown: return nil
    }
  }

  /// Whether a value passes. An empty value passes only what says "not" or "is empty".
  static func test(
    _ comparison: FilterOperator, _ operand: FilterOperand, on shape: ValueShape, _ context: DatabaseContext, _ names: ValueNames
  ) -> ((ComputedValue) -> Bool)? {
    switch comparison {
    case .isEmpty: return \.isEmpty
    case .isNotEmpty: return { !$0.isEmpty }
    case .notEquals: return test(.equals, operand, on: shape, context, names).map { test in { !test($0) } }
    case .notContains: return test(.contains, operand, on: shape, context, names).map { test in { !test($0) } }
    default: break
    }
    guard let test = item(comparison, operand, on: shape, context, names) else { return nil }
    return { $0.elements.contains(where: test) }
  }

  private static func item(
    _ comparison: FilterOperator, _ operand: FilterOperand, on shape: ValueShape, _ context: DatabaseContext, _ names: ValueNames
  ) -> ((ComputedValue) -> Bool)? {
    func fits(_ shapes: ValueShape...) -> Bool { shape == .unknown || shape == .list || shapes.contains(shape) }
    switch operand {
    case .none: return nil
    case .text(let text):
      guard fits(.text, .options, .pages, .tags, .files), let test = words(comparison, TextFolding.searchable(text)) else { return nil }
      return { value in names.words(of: value).contains { test(TextFolding.searchable($0)) } }
    case .number(let number):
      guard fits(.number), let test = order(comparison, number) else { return nil }
      return { value in if case .number(let own) = value { test(own) } else { false } }
    case .flag(let flag):
      guard fits(.flag), comparison == .equals || comparison == .contains else { return nil }
      return { $0 == .flag(flag) }
    case .options(let ids):
      let wanted = Set(ids.filter { names.option($0) != nil })
      guard fits(.options), comparison == .equals || comparison == .contains, !wanted.isEmpty else { return nil }
      return { value in if case .options(let own) = value { own.contains(where: wanted.contains) } else { false } }
    case .pages(let ids):
      let wanted = Set(ids.filter { names.page($0) != nil })
      guard fits(.pages), comparison == .equals || comparison == .contains, !wanted.isEmpty else { return nil }
      return { value in if case .pages(let own) = value { own.contains(where: wanted.contains) } else { false } }
    case .tags(let ids):
      let wanted = Set(ids.filter { names.tag($0) != nil })
      guard fits(.tags), comparison == .equals || comparison == .contains, !wanted.isEmpty else { return nil }
      return { value in if case .tags(let own) = value { own.contains(where: wanted.contains) } else { false } }
    case .day(let day): return fits(.date) ? date(comparison, day) : nil
    case .relativeDay(let relative): return fits(.date) ? date(comparison, relative.day(from: context.today)) : nil
    case .span(let span):
      guard fits(.date), comparison == .within || comparison == .equals else { return nil }
      let days = span.days(from: context.today, firstWeekday: context.firstWeekday)
      return { value in if case .date(let own) = value { own.start <= days.upperBound && own.lastDay >= days.lowerBound } else { false } }
    }
  }

  private static func words(_ comparison: FilterOperator, _ wanted: String) -> ((String) -> Bool)? {
    guard !wanted.allSatisfy(\.isWhitespace) else { return nil }
    return switch comparison {
    case .equals: { $0 == wanted }
    case .contains: { $0.range(of: wanted) != nil }
    case .startsWith: { $0.hasPrefix(wanted) }
    case .endsWith: { $0.hasSuffix(wanted) }
    default: nil
    }
  }

  private static func order<Value: Comparable>(_ comparison: FilterOperator, _ wanted: Value) -> ((Value) -> Bool)? {
    switch comparison {
    case .equals, .contains: { $0 == wanted }
    case .greater, .after: { $0 > wanted }
    case .greaterOrEqual, .onOrAfter: { $0 >= wanted }
    case .less, .before: { $0 < wanted }
    case .lessOrEqual, .onOrBefore: { $0 <= wanted }
    default: nil
    }
  }

  /// A range is on every one of its days, and before or after a day by its first.
  private static func date(_ comparison: FilterOperator, _ day: CivilDate) -> ((ComputedValue) -> Bool)? {
    if comparison == .equals || comparison == .contains {
      return { value in if case .date(let own) = value { own.start <= day && own.lastDay >= day } else { false } }
    }
    guard let test = order(comparison, day) else { return nil }
    return { value in if case .date(let own) = value { test(own.start) } else { false } }
  }
}
