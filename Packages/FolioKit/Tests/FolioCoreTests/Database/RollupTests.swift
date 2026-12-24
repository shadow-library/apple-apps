import Foundation
import ShadowCore
import ShadowStore
import Testing

@testable import FolioCore

@Suite("Rollups and formulas", TestTimeLimit.standard)
struct RollupTests {
  private static let day = DatabaseDay.today

  private static func date(_ offset: Int, _ last: Int? = nil) -> ComputedValue { .date(DateValue(day.adding(days: offset), end: last.map { day.adding(days: $0) })) }

  private static let numbers: [ComputedValue] = [.number(4), .empty, .number(1), .number(4), .number(3)]
  private static let dates: [ComputedValue] = [date(3), date(-2, 6), .empty]

  @Test func shouldWorkOutEveryFunction() {
    let numbers: [(RollupFunction, ComputedValue)] = [
      (.showAll, .list([.number(4), .number(1), .number(4), .number(3)])), (.showUnique, .list([.number(4), .number(1), .number(3)])), (.countAll, .number(5)),
      (.countValues, .number(4)), (.countUnique, .number(3)), (.countEmpty, .number(1)), (.percentEmpty, .number(Decimal(string: "0.2") ?? 0)),
      (.percentFilled, .number(Decimal(string: "0.8") ?? 0)), (.sum, .number(12)), (.average, .number(3)), (.median, .number(Decimal(string: "3.5") ?? 0)), (.minimum, .number(1)),
      (.maximum, .number(4)), (.range, .number(3)), (.earliest, .empty), (.latest, .empty), (.percentChecked, .number(0)),
    ]
    #expect(numbers.count == RollupFunction.allCases.count)
    for (function, expected) in numbers { #expect(function.result(over: Self.numbers) == expected, "\(function)") }
    #expect(RollupFunction.percentChecked.result(over: [.flag(true), .flag(false), .flag(true)]) == .number(Decimal(string: "0.6667") ?? 0))
    let dates: [(RollupFunction, ComputedValue)] = [(.earliest, Self.date(-2)), (.latest, Self.date(6)), (.minimum, Self.date(-2)), (.range, .number(8)), (.sum, .empty)]
    for (function, expected) in dates { #expect(function.result(over: Self.dates) == expected, "\(function)") }
    for function in RollupFunction.allCases {
      let nothing = function.result(over: [])
      #expect(nothing.isEmpty || nothing == .number(0), "\(function)")
      if ![.showAll, .showUnique].contains(function), !function.isCount, !function.isPercent { #expect(function.result(over: [.number(1), .loop]) == .loop, "\(function)") }
    }
  }

  private struct Shop {
    let desk: TestDesk
    let orders: PageID
    let items: PageID
    let price: PropertyID
    let copied: PropertyID
    /// On orders, naming items.
    let lines: PropertyID
    /// On items, showing the orders that name them.
    let usedIn: PropertyID
    let itemRows: [PageID]
    let orderRows: [PageID]

    static func make() async throws -> Shop {
      let desk = try TestDesk()
      let writes = desk.databases
      let (orders, items) = (try await desk.newDatabase("Orders"), try await desk.newDatabase("Items"))
      let price = try await writes.addProperty(PropertyDraft("Price", .number), to: items)
      var formula = PropertyDraft("Copied", .formula)
      formula.config.formula = price.text
      let copied = try await writes.addProperty(formula, to: items)
      let (lines, usedIn) = try await writes.addTwoWayRelation("Lines", in: orders, to: items, otherName: "Used In")
      var (itemRows, orderRows) = ([PageID](), [PageID]())
      for number in 1...3 { itemRows.append(try await writes.addRow(to: items, title: "Item \(number)", cells: [price: .number(Decimal(number))])) }
      for number in 1...2 { orderRows.append(try await writes.addRow(to: orders, title: "Order \(number)")) }
      try await writes.set(.relation(itemRows), of: .property(lines), in: [orderRows[0]])
      try await writes.set(.relation([itemRows[2]]), of: .property(lines), in: [orderRows[1]])
      return Shop(
        desk: desk, orders: orders, items: items, price: price, copied: copied, lines: lines, usedIn: usedIn, itemRows: itemRows, orderRows: orderRows)
    }

    func addRollup(_ name: String, to database: PageID, through relation: PropertyID, _ field: FieldKey?, _ function: RollupFunction) async throws -> PropertyID {
      var draft = PropertyDraft(name, .rollup)
      draft.config.rollupRelation = relation
      draft.config.rollupField = field
      draft.config.rollupFunction = function
      return try await desk.databases.addProperty(draft, to: database)
    }

    func values(_ property: PropertyID, in database: PageID) async throws -> [ComputedValue] {
      try await desk.snapshot(database, formulas: SumFormula.compile).rows.map { $0[.property(property)] }
    }
  }

  @Test func shouldLookThroughARelationFromEitherSide() async throws {
    let shop = try await Shop.make()
    let total = try await shop.addRollup("Total", to: shop.orders, through: shop.lines, .property(shop.price), .sum)
    let names = try await shop.addRollup("Names", to: shop.orders, through: shop.lines, .title, .showAll)
    let formulas = try await shop.addRollup("Formulas", to: shop.orders, through: shop.lines, .property(shop.copied), .maximum)
    let count = try await shop.addRollup("Orders", to: shop.items, through: shop.usedIn, nil, .countAll)
    #expect(try await shop.values(total, in: shop.orders) == [.number(6), .number(3)])
    #expect(try await shop.values(names, in: shop.orders) == [.list([.text("Item 1"), .text("Item 2"), .text("Item 3")]), .list([.text("Item 3")])])
    #expect(try await shop.values(formulas, in: shop.orders) == [.number(3), .number(3)])
    #expect(try await shop.values(count, in: shop.items) == [.number(1), .number(1), .number(2)])
    let far = try await shop.addRollup("Totals", to: shop.items, through: shop.usedIn, .property(total), .average)
    #expect(try await shop.values(far, in: shop.items) == [.number(6), .number(6), .number(Decimal(string: "4.5") ?? 0)], "a rollup of rollups")
    try await shop.desk.databases.trashRows([shop.itemRows[2]])
    #expect(try await shop.values(total, in: shop.orders) == [.number(3), .empty])
    let context = shop.desk.databaseContext(SumFormula.compile)
    let detail = try await shop.desk.workspace.read { try RowDetail.load(shop.orderRows[0], context: context, in: $0) }
    #expect(detail?[.property(total)]?.value == .number(3) && detail?[.property(formulas)]?.value == .number(2))
    #expect(detail?[.property(formulas)]?.field.shape == .number)
    let item = try await shop.desk.workspace.read { try RowDetail.load(shop.itemRows[0], context: context, in: $0) }
    #expect(item?[.property(shop.usedIn)]?.value == .pages([shop.orderRows[0]]) && item?[.property(shop.usedIn)]?.nearSide == shop.lines)
    #expect(item?[.property(shop.usedIn)]?.stored == nil && item?[.property(shop.usedIn)]?.field.isEditable == true)
  }

  /// The value of one field as it is.
  private struct Echo: CompiledFormula {
    let source: String
    var references: Set<FieldKey> { Set([FieldKey(source)].compactMap(\.self)) }
    func value(for row: FormulaRow) -> ComputedValue { FieldKey(source).map(row.value) ?? .empty }
  }

  @Test func shouldFilterByTheFirstAndLastDateOfAFormula() async throws {
    let shop = try await Shop.make()
    let writes = shop.desk.databases
    let made = try await writes.addProperty(PropertyDraft("Made", .date), to: shop.items)
    var formula = PropertyDraft("Copy of Made", .formula)
    formula.config.formula = made.text
    let copy = try await writes.addProperty(formula, to: shop.items)
    for (index, row) in shop.itemRows.enumerated() { try await writes.set(.day(Self.day.adding(days: index)), of: .property(made), in: [row]) }
    let first = try await shop.addRollup("First", to: shop.orders, through: shop.lines, .property(copy), .minimum)
    func found(_ comparison: FilterOperator, _ operand: FilterOperand) async throws -> [String] {
      try await shop.desk.snapshot(shop.orders, formulas: { Echo(source: $0) }) { $0.filter = .condition(FilterCondition(.property(first), comparison, operand)) }.rows.map(\.title)
    }
    #expect(try await found(.before, .day(Self.day.adding(days: 1))) == ["Order 1"])
    #expect(try await found(.onOrAfter, .relativeDay(.tomorrow)) == ["Order 2"])
  }

  @Test func shouldSayWhenARollupHasNothingToLookThrough() async throws {
    let shop = try await Shop.make()
    let gone = try await shop.addRollup("Gone", to: shop.orders, through: .new(), .title, .countAll)
    let noField = try await shop.addRollup("No Field", to: shop.orders, through: shop.lines, .property(.new()), .sum)
    let total = try await shop.addRollup("Total", to: shop.orders, through: shop.lines, .property(shop.price), .sum)
    #expect(try await shop.values(gone, in: shop.orders)[0] == .brokenRollup)
    #expect(try await shop.values(noField, in: shop.orders)[0] == .brokenRollup)
    try await shop.desk.databases.deleteProperty(shop.price)
    #expect(try await shop.values(total, in: shop.orders)[0] == .brokenRollup)
    #expect(try await shop.values(shop.copied, in: shop.items)[0].isEmpty == false)
  }

  @Test func shouldFindLoopsWithoutTouchingRowsOutsideThem() async throws {
    let desk = try TestDesk()
    let writes = desk.databases
    let database = try await desk.newDatabase()
    let own = try await writes.addProperty(PropertyDraft("Own", .number), to: database)
    var relation = PropertyDraft("Parts", .relation)
    relation.config.relatedDatabase = database
    let parts = try await writes.addProperty(relation, to: database)
    let sum = try await writes.addProperty(PropertyDraft("Sum", .formula), to: database)
    var draft = PropertyDraft("Parts' Sum", .rollup)
    draft.config.rollupRelation = parts
    draft.config.rollupField = .property(sum)
    draft.config.rollupFunction = .sum
    let below = try await writes.addProperty(draft, to: database)
    try await writes.configureProperty(sum) { $0.formula = "\(own.text) \(below.text)" }
    var rows = [PageID]()
    for number in 0..<5 { rows.append(try await writes.addRow(to: database, title: "\(number)", cells: [own: .number(1)])) }
    // 0 holds 1 and 2, 1 holds 2: a tree. 3 and 4 hold each other.
    for (row, targets) in [(0, [1, 2]), (1, [2]), (3, [4]), (4, [3])] { try await writes.set(.relation(targets.map { rows[$0] }), of: .property(parts), in: [rows[row]]) }
    let values = try await desk.snapshot(database, formulas: SumFormula.compile).rows.map { $0[.property(sum)] }
    #expect(values == [.number(4), .number(2), .number(1), .loop, .loop])
    try await writes.configureProperty(sum) { $0.formula = sum.text }
    #expect(try await desk.snapshot(database, formulas: SumFormula.compile).rows.allSatisfy { $0[.property(sum)] == .loop })
    #expect(try await desk.snapshot(database).rows.allSatisfy { $0[.property(sum)] == .formulasUnavailable })
  }

  @Test func shouldFollowADeepChainOfRows() async throws {
    let desk = try TestDesk()
    let writes = desk.databases
    let database = try await desk.newDatabase()
    var relation = PropertyDraft("Next", .relation)
    relation.config.relatedDatabase = database
    let next = try await writes.addProperty(relation, to: database)
    var rollup = PropertyDraft("Depth", .rollup)
    rollup.config.rollupRelation = next
    rollup.config.rollupFunction = .sum
    let below = try await writes.addProperty(rollup, to: database)
    var formula = PropertyDraft("Total", .formula)
    let own = try await writes.addProperty(PropertyDraft("One", .number), to: database)
    formula.config.formula = "\(own.text) \(below.text)"
    let total = try await writes.addProperty(formula, to: database)
    try await writes.configureProperty(below) { $0.rollupField = .property(total) }
    let count = 400
    try await desk.workspace.write { moment, transaction in
      let ids = (0..<count).map { _ in moment.newID() as PageID }
      for (index, rank) in (Rank.between(nil, nil, count: count) ?? []).enumerated() {
        try PageRecord(id: ids[index], createdAt: moment.millis, place: PagePlace(.database(database), rank: rank)).create(in: &transaction)
        try CellRecord(row: ids[index], property: own, value: .number(1)).create(in: &transaction)
        if index + 1 < count { try CellRecord(row: ids[index], property: next, value: .relation([ids[index + 1]])).create(in: &transaction) }
      }
    }
    let snapshot = try await desk.snapshot(database, formulas: SumFormula.compile)
    #expect(snapshot.rows.first?[.property(total)] == .number(Decimal(count)))
    let context = desk.databaseContext(SumFormula.compile)
    let (first, third) = (snapshot.rows[0].id, snapshot.rows[2].id)
    try await writes.trashRows([third])
    for (row, expected) in [(first, 2), (third, count - 2)] {
      let detail = try await desk.workspace.read { try RowDetail.load(row, context: context, in: $0) }
      #expect(detail?[.property(total)]?.value == .number(Decimal(expected)), "a row in the trash is worked out for itself only")
    }
  }

  @Test func shouldSortFilterAndGroupByWhatIsWorkedOut() async throws {
    let shop = try await Shop.make()
    let count = try await shop.addRollup("Orders", to: shop.items, through: shop.usedIn, nil, .countAll)
    let field = FieldKey.property(count)
    let snapshot = try await shop.desk.snapshot(shop.items) { view in
      view.sorts = [SortRule(field, ascending: false)]
      view.filter = .condition(FilterCondition(field, .greaterOrEqual, .number(1)))
      view.grouping = GroupingRule(field)
    }
    #expect(snapshot.rows.map(\.title) == ["Item 3", "Item 1", "Item 2"] && snapshot.groups.map(\.key) == [.number(1), .number(2), .none])
    #expect(snapshot.field(field)?.shape == .number && snapshot.field(field)?.isEditable == false)
    let grouped = try await shop.desk.snapshot(shop.items) { $0.grouping = GroupingRule(.property(shop.usedIn)) }
    #expect(grouped.groups.map(\.key) == [.page(shop.orderRows[0]), .page(shop.orderRows[1]), .none])
    #expect(grouped.title(of: grouped.groups[0].key, in: ValueText(grouped.lookup, locale: Locale(identifier: "en_US"))) == "Order 1")
  }
}
