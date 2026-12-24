import GRDB
import ShadowCore
import ShadowStore
import ShadowTestSupport
import Testing

@testable import FolioCore

/// A page with a table of two columns and two rows and a picture with a caption, on several devices.
private struct SharedTable {
  let desks: [TestDesk]
  let page: PageID
  let table = Block(.table, attributes: Self.columns(["a", "b"]))
  let row = Block(.tableRow, attributes: Self.cells(["a": "Monday", "b": "rain"]))
  let other = Block(.tableRow, attributes: Self.cells(["a": "Tuesday"]))
  let image: Block

  init(_ count: Int) async throws {
    let desks = try (0..<count).map { try TestDesk(seed: UInt64($0 + 1)) }
    var image = Block(.image)
    image.attributes.caption = "Lake"
    self.image = image
    self.desks = desks
    page = try await desks[0].addPage(
      "Shared", [BlockBranch(table, [BlockBranch(row), BlockBranch(other)]), BlockBranch(image), BlockBranch(Block(.paragraph, "last"))])
    try await sync()
  }

  static func columns(_ ids: [String]) -> BlockAttributes {
    var attributes = BlockAttributes()
    attributes.tableColumns = ids.map { TableColumn(id: $0) }
    return attributes
  }

  static func cells(_ cells: [String: RichText]) -> BlockAttributes {
    var attributes = BlockAttributes()
    attributes.cells = cells
    return attributes
  }

  func cell(_ column: String) -> TextPlace { .cell(row.id, column: column) }
  var caption: TextPlace { .caption(image.id) }

  /// Every device gets everything and settles what was lost, until nothing is left to pass on.
  func sync(_ chosen: [TestDesk]? = nil) async throws {
    let desks = chosen ?? desks
    for _ in 0..<4 {
      for desk in desks { for other in desks where other !== desk { try await desk.send(to: other) } }
      for desk in desks { try await ConflictKeeper(desk.workspace).keep() }
    }
  }

  func write(_ text: RichText, at place: TextPlace, on index: Int, after seconds: Double = 0) async throws {
    desks[index].advance(by: seconds)
    try await desks[index].edit(page) { $0.setText(text, at: place) }
  }

  func texts(_ places: [TextPlace], on index: Int = 0) async throws -> [String?] {
    let tree = try await desks[index].blocks(of: page)
    return places.map { tree.text(at: $0)?.plain }
  }

  func conflicts(on index: Int = 0) async throws -> [ConflictItem] { try await desks[index].workspace.read { try ConflictList.load(in: $0) }.items }

  /// All devices show the same page and the same conflicts, which are returned.
  @discardableResult
  func expectSame(_ comment: Comment? = nil) async throws -> [ConflictItem] {
    let (first, tree) = (try await conflicts(), try await desks[0].blocks(of: page))
    for index in desks.indices.dropFirst() {
      let (others, theirs) = (try await conflicts(on: index), try await desks[index].blocks(of: page))
      #expect(others == first && theirs == tree, comment)
    }
    return first
  }

  func written() async throws -> Int {
    var count = 0
    for desk in desks { count += try await desk.workspace.store.pendingChanges(limit: .max).count }
    return count
  }

  func stored(_ block: BlockID, on index: Int = 0) async throws -> [String: JSONValue] {
    let state = try await desks[index].workspace.store.read { transaction in try transaction.state(of: block.ref) }
    guard case .record(let record) = state else { return [:] }
    return record.fields.reduce(into: [:]) { $0[$1.key.description] = $1.value.value }
  }
}

@Suite("Conflicts in cells and captions", TestTimeLimit.standard)
struct CellConflictTests {
  @Test(arguments: [[0, 1], [1, 0]])
  func shouldKeepTheCellsOfBothDevices(_ order: [Int]) async throws {
    let shared = try await SharedTable(2)
    try await shared.write("Monday 9", at: shared.cell("a"), on: order[0])
    try await shared.write("snow", at: shared.cell("b"), on: order[1], after: 10)
    try await shared.sync()
    #expect(try await shared.expectSame().isEmpty)
    #expect(try await shared.texts([shared.cell("a"), shared.cell("b")]) == ["Monday 9", "snow"])
    let written = try await shared.written()
    try await shared.sync()
    #expect(try await shared.written() == written, "once every device has seen it, nothing is written any more")
  }

  @Test(arguments: [[0, 1, 2], [0, 2, 1], [1, 0, 2], [1, 2, 0], [2, 0, 1], [2, 1, 0]])
  func shouldKeepTheCellsOfThreeDevicesInAnyOrder(_ order: [Int]) async throws {
    let shared = try await SharedTable(3)
    try await shared.write("Monday 9", at: shared.cell("a"), on: 0)
    try await shared.write("snow", at: shared.cell("b"), on: 1, after: 10)
    try await shared.write("new column", at: shared.cell("c"), on: 2, after: 20)
    // One device hears of the others in this order and settles after each.
    for index in order where index != 1 {
      try await shared.desks[index].send(to: shared.desks[1])
      try await ConflictKeeper(shared.desks[1].workspace).keep()
    }
    for index in order { for other in 0..<3 where other != index { try await shared.desks[index].send(to: shared.desks[other]) } }
    try await shared.sync()
    #expect(try await shared.expectSame().isEmpty)
    #expect(try await shared.texts([shared.cell("a"), shared.cell("b"), shared.cell("c")]) == ["Monday 9", "snow", "new column"])
  }

  @Test func shouldKeepACellEmptyThatOnlyOneDeviceEmptied() async throws {
    let shared = try await SharedTable(2)
    try await shared.write(.empty, at: shared.cell("a"), on: 0)
    try await shared.write("snow", at: shared.cell("b"), on: 1, after: 10)
    try await shared.sync()
    #expect(try await shared.expectSame().isEmpty)
    #expect(try await shared.texts([shared.cell("a"), shared.cell("b")]) == ["", "snow"])
  }

  @Test func shouldLeaveALostCellItCannotReadToNewerVersions() async throws {
    let shared = try await SharedTable(3)
    let chart: JSONValue = ["cells": ["a": ["chart": [1, 2]], "b": ["rain"]], "versions": ["cells": ["a": ["newer": 1]]]]
    try await shared.desks[0].workspace.store.write { transaction in _ = try transaction.set(shared.row.id.ref, ["attributes": chart]) }
    try await shared.desks[0].send(to: shared.desks[1])
    try await shared.write("snow", at: shared.cell("b"), on: 2, after: 10)
    try await shared.desks[2].send(to: shared.desks[1])
    let before = try await shared.stored(shared.row.id, on: 1)
    #expect(try await ConflictKeeper(shared.desks[1].workspace).keep() == 0)
    // An empty text under the version of the chart would take it away from the device that can put it back.
    #expect(try await shared.stored(shared.row.id, on: 1) == before)
    #expect(try await shared.texts([shared.cell("a"), shared.cell("b")], on: 1) == ["Monday", "snow"])
  }

  @Test(arguments: ConflictChoice.allCases)
  func shouldAskAboutACellTwoDevicesChanged(_ choice: ConflictChoice) async throws {
    let shared = try await SharedTable(3)
    try await shared.desks[0].edit(shared.page) { tree in
      tree.setText("mine", at: shared.cell("a"))
      tree.setText("only mine", at: shared.cell("b"))
    }
    try await shared.write("theirs", at: shared.cell("a"), on: 1, after: 10)
    try await shared.sync()
    let conflicts = try await shared.expectSame()
    let conflict = try #require(conflicts.first)
    #expect(conflicts.count == 1 && conflict.kept == "mine" && conflict.current == "theirs" && conflict.block == shared.row.id)
    #expect(conflict.place == .cell(column: "a") && conflict.textPlace == shared.cell("a") && conflict.type == .known(.tableRow))
    #expect(try await shared.texts([shared.cell("b")]) == ["only mine"], "the cell beside it is put back all the same")
    #expect(try await ConflictWrites(shared.desks[2].workspace).resolve([conflict.id], choice) == 1)
    try await shared.sync()
    #expect(try await shared.expectSame().isEmpty)
    #expect(try await shared.texts([shared.cell("a"), shared.cell("b")]) == [choice == .useKept ? "mine" : "theirs", "only mine"])
    let tree = try await shared.desks[1].blocks(of: shared.page)
    let beside = tree.roots.compactMap { tree[$0] }
    #expect(beside.map(\.type.known) == (choice == .keepBoth ? [.table, .paragraph, .image, .paragraph] : [.table, .image, .paragraph]))
    if choice == .keepBoth { #expect(beside[1].text == "mine") }
  }

  @Test(arguments: [ConflictChoice.keepCurrent, .useKept], [false, true])
  func shouldAskAboutACellAgainOnceItsChoiceIsTakenBack(_ choice: ConflictChoice, _ removing: Bool) async throws {
    let shared = try await SharedTable(2)
    try await shared.write("mine", at: shared.cell("a"), on: 0)
    shared.desks[1].advance(by: 10)
    try await shared.desks[1].edit(shared.page) { tree in if removing { tree.remove(shared.row.id) } else { tree.setText("theirs", at: shared.cell("a")) } }
    try await shared.sync()
    let conflicts = try await shared.expectSame()
    let conflict = try #require(conflicts.first)
    let before = try await shared.texts([shared.cell("a"), shared.cell("b")])
    let writes = ConflictWrites(shared.desks[0].workspace)
    #expect(conflict.canReopen(after: choice) && !conflict.canReopen(after: .keepBoth))
    #expect(try await writes.resolve([conflict.id], choice) == 1)
    try await shared.sync()
    shared.desks[0].advance(by: 5)
    #expect(try await writes.reopen([conflict]) == 1)
    try await shared.sync()
    #expect(try await shared.expectSame() == conflicts)
    #expect(try await shared.texts([shared.cell("a"), shared.cell("b")]) == before)
  }

  @Test func shouldAskAboutACaptionAgainOnceItsChoiceIsTakenBack() async throws {
    let shared = try await SharedTable(2)
    try await shared.write("mine", at: shared.caption, on: 0)
    try await shared.write("theirs", at: shared.caption, on: 1, after: 10)
    try await shared.sync()
    let conflicts = try await shared.expectSame()
    let conflict = try #require(conflicts.first)
    let writes = ConflictWrites(shared.desks[0].workspace)
    try await writes.resolve([conflict.id], .useKept)
    #expect(try await shared.texts([shared.caption]) == ["mine"])
    #expect(try await writes.reopen([conflict]) == 1)
    try await shared.sync()
    #expect(try await shared.expectSame() == conflicts)
    #expect(try await shared.texts([shared.caption]) == ["theirs"])
  }

  @Test(arguments: [false, true])
  func shouldAskAboutACellWhoseRowWasRemoved(_ isTypedLater: Bool) async throws {
    for choice in [ConflictChoice.useKept, .keepBoth] {
      let shared = try await SharedTable(3)
      shared.desks[isTypedLater ? 0 : 1].advance(by: 10)
      try await shared.write("typed on", at: shared.cell("b"), on: 0)
      try await shared.desks[1].edit(shared.page) { $0.remove(shared.row.id) }
      try await shared.sync()
      let conflicts = try await shared.expectSame()
      let conflict = try #require(conflicts.first)
      #expect(conflicts.count == 1 && conflict.current == nil && conflict.kept == "typed on" && conflict.place == .cell(column: "b"))
      try await ConflictWrites(shared.desks[2].workspace).resolve([conflict.id], choice)
      try await shared.sync()
      #expect(try await shared.expectSame().isEmpty)
      let tree = try await shared.desks[1].blocks(of: shared.page)
      if choice == .useKept {
        #expect(tree.text(at: shared.cell("b")) == "typed on" && tree.text(at: shared.cell("a")) == "Monday")
        #expect(tree.table(shared.table.id)?.rows == [shared.row.id, shared.other.id])
      } else {
        #expect(!tree.contains(shared.row.id) && tree.roots.count == 4 && tree[tree.roots[1]]?.text == "typed on")
      }
    }
  }

  @Test func shouldKeepNothingOfARowThatWasRemovedAsItWas() async throws {
    let shared = try await SharedTable(2)
    try await shared.write("snow", at: shared.cell("b"), on: 0)
    try await shared.sync()
    try await shared.desks[1].edit(shared.page) { $0.remove(shared.row.id) }
    try await shared.desks[0].edit(shared.page) { tree in tree.update(shared.row.id) { $0.attributes.color = .red } }
    try await shared.sync()
    #expect(try await shared.expectSame().isEmpty)
    #expect(try await !shared.desks[0].blocks(of: shared.page).contains(shared.row.id))
  }

  /// Another device's cell was lost to a row that is removed before the loss is settled.
  @Test func shouldAskAboutACellLostBeforeItsRowWasRemoved() async throws {
    let shared = try await SharedTable(3)
    try await shared.write("mine", at: shared.cell("a"), on: 0)
    try await shared.write("theirs", at: shared.cell("b"), on: 1, after: 10)
    try await shared.desks[1].send(to: shared.desks[0])
    shared.desks[1].advance(by: 10)
    try await shared.desks[1].edit(shared.page) { $0.remove(shared.row.id) }
    try await shared.desks[1].send(to: shared.desks[0])
    try await shared.sync()
    let conflicts = try await shared.expectSame()
    #expect(conflicts.map(\.kept) == ["mine"] && conflicts[0].place == .cell(column: "a") && conflicts[0].current == nil)
  }

  @Test(arguments: [false, true])
  func shouldBearAColumnRemovedWhileItsCellWasTyped(_ isTypedLater: Bool) async throws {
    let shared = try await SharedTable(2)
    try await shared.write("typed on", at: shared.cell("b"), on: 0, after: isTypedLater ? 10 : 0)
    if !isTypedLater { shared.desks[1].advance(by: 10) }
    try await shared.desks[1].edit(shared.page) { tree in
      tree.setText(.empty, at: shared.cell("b"))
      tree.update(shared.table.id) { $0.attributes = SharedTable.columns(["a"]) }
    }
    try await shared.sync()
    let conflicts = try await shared.expectSame()
    func columns() async throws -> [String]? { try await shared.desks[1].blocks(of: shared.page).table(shared.table.id)?.columns.map(\.id) }
    if isTypedLater {
      #expect(conflicts.isEmpty)
      #expect(try await shared.texts([shared.cell("b")]) == ["typed on"], "a column that has words is shown again")
    } else {
      #expect(try await columns() == ["a"])
      #expect(conflicts.map(\.kept) == ["typed on"])
      #expect(conflicts.first?.current == .empty && conflicts.first?.place == .cell(column: "b"))
      try await ConflictWrites(shared.desks[0].workspace).resolve(conflicts.map(\.id), .useKept)
      try await shared.sync()
      #expect(try await shared.expectSame().isEmpty)
    }
    #expect(try await columns() == ["a", "b"])
  }

  @Test func shouldTreatCaptionsAsCells() async throws {
    let shared = try await SharedTable(2)
    try await shared.write("Lake at noon", at: shared.caption, on: 0)
    shared.desks[1].advance(by: 10)
    try await shared.desks[1].edit(shared.page) { tree in tree.update(shared.image.id) { $0.attributes.widthPermille = 500 } }
    try await shared.sync()
    #expect(try await shared.expectSame().isEmpty)
    let block = try #require(try await shared.desks[1].blocks(of: shared.page)[shared.image.id])
    #expect(block.attributes.caption == "Lake at noon" && block.attributes.widthPermille == 500)

    try await shared.write("mine", at: shared.caption, on: 0, after: 20)
    try await shared.write("theirs", at: shared.caption, on: 1, after: 30)
    try await shared.sync()
    let conflicts = try await shared.expectSame()
    #expect(conflicts.map(\.kept) == ["mine"] && conflicts[0].place == .caption && conflicts[0].current == "theirs" && conflicts[0].textPlace == shared.caption)
    try await ConflictWrites(shared.desks[1].workspace).resolve(conflicts.map(\.id), .useKept)
    try await shared.sync()
    #expect(try await shared.expectSame().isEmpty)
    #expect(try await shared.texts([shared.caption]) == ["mine"])
  }

  /// Everything else about a block is one value: the later device's color, width and picture win, even when only its caption was typed in.
  @Test func shouldLeaveTheOtherAttributesToTheLastWriter() async throws {
    let shared = try await SharedTable(2)
    try await shared.desks[0].edit(shared.page) { tree in tree.update(shared.image.id) { $0.attributes.widthPermille = 500 } }
    try await shared.write("Lake at noon", at: shared.caption, on: 1, after: 10)
    try await shared.sync()
    #expect(try await shared.expectSame().isEmpty)
    let block = try #require(try await shared.desks[0].blocks(of: shared.page)[shared.image.id])
    #expect(block.attributes.caption == "Lake at noon" && block.attributes.widthPermille == nil)
  }

  @Test func shouldLetGoOfACellWhoseTextIsBack() async throws {
    let shared = try await SharedTable(2)
    try await shared.write("mine", at: shared.cell("a"), on: 0)
    try await shared.write("theirs", at: shared.cell("a"), on: 1, after: 10)
    try await shared.sync()
    #expect(try await shared.conflicts().count == 1)
    try await shared.write("mine", at: shared.cell("a"), on: 0, after: 20)
    #expect(try await shared.conflicts().isEmpty, "it is out of the list at once")
    try await shared.sync()
    #expect(try await shared.desks[1].workspace.read { try $0.conflicts(on: shared.page) }.isEmpty)
  }

  @Test func shouldKeepACellThatArrivedWhileItWasBeingTyped() async throws {
    let shared = try await SharedTable(2)
    let (desk, page) = (shared.desks[0], shared.page)
    let base = try await desk.blocks(of: page)
    var edited = base
    edited.setText("typing here", at: shared.cell("a"))
    try await shared.desks[1].edit(page) { tree in
      tree.setText("arrived", at: shared.cell("a"))
      tree.setText("beside it", at: shared.cell("b"))
      tree.setText("arrived too", at: shared.caption)
    }
    try await shared.desks[1].send(to: desk)
    let stored = try await desk.blocks(of: page)
    let rebased = edited.rebased(from: base, onto: stored)
    #expect(rebased.text(at: shared.cell("a")) == "typing here" && rebased.text(at: shared.cell("b")) == "beside it" && rebased.text(at: shared.caption) == "arrived too")
    let receipt = try await desk.workspace.write { moment, transaction in try BlockWrites.commit(rebased, from: stored, at: moment, in: &transaction) }
    #expect(receipt.versions.isEmpty && receipt.attributeVersions.keys.map(\.self) == [shared.row.id])
    let kept = try await desk.workspace.read { try $0.conflicts(on: page) }
    #expect(kept.map(\.text) == ["arrived"] && kept.map(\.place) == [.cell(column: "a")])

    // What was written counts as seen, and so does nothing else that arrives.
    var next = rebased
    next.take(receipt)
    let before = next
    next.setText("typing here on", at: shared.cell("a"))
    try await desk.workspace.write { [next] moment, transaction in _ = try BlockWrites.commit(next, from: before, at: moment, in: &transaction) }
    #expect(try await desk.workspace.read { try $0.conflicts(on: page) }.count == 1)
  }

  /// Saved over a page that changed since it was read, without the editor having followed it.
  @Test func shouldKeepACellAndACaptionWrittenOverUnseen() async throws {
    let shared = try await SharedTable(2)
    let (desk, page) = (shared.desks[0], shared.page)
    let base = try await desk.blocks(of: page)
    try await shared.write("arrived", at: shared.cell("a"), on: 1)
    try await shared.write("noon", at: shared.caption, on: 1)
    try await shared.write("snow", at: .cell(shared.other.id, column: "b"), on: 1)
    try await shared.desks[1].send(to: desk)
    var edited = base
    edited.setText("mine", at: shared.cell("a"))
    edited.setText(.empty, at: shared.caption)
    edited.remove(shared.other.id)
    try await desk.workspace.write { [edited] moment, transaction in _ = try BlockWrites.commit(edited, from: base, at: moment, in: &transaction) }
    let kept = try await desk.workspace.read { try $0.conflicts(on: page) }
    #expect(Set(kept.map(\.text)) == ["arrived", "noon", "snow"])
    #expect(Set(kept.map(\.place)) == [.cell(column: "a"), .caption, .cell(column: "b")])
    try await shared.sync()
    #expect(try await shared.expectSame().count == 3, "the other device keeps the same ones")
  }

  @Test func shouldWriteNothingExtraWhenNobodyWritesAtOnce() async throws {
    let shared = try await SharedTable(2)
    #expect(try await shared.stored(shared.row.id)["attributes"] == ["cells": ["a": ["Monday"], "b": ["rain"]]], "a cell nobody edited has no version")
    let start = try await shared.written()
    try await shared.write("Monday 9", at: shared.cell("a"), on: 0, after: 10)
    try await shared.sync()
    try await shared.write("snow", at: shared.cell("b"), on: 1, after: 20)
    try await shared.sync()
    try await shared.write("Monday, the 9th", at: shared.cell("a"), on: 1, after: 10)
    try await shared.sync()
    shared.desks[0].advance(by: 30)
    try await shared.desks[0].edit(shared.page) { $0.remove(shared.row.id) }
    try await shared.sync()
    #expect(try await shared.written() == start + 4, "each edit writes its row and nothing else")
    #expect(try await shared.expectSame().isEmpty)
    for desk in shared.desks { #expect(try await !desk.workspace.store.read { try $0.database.tableExists(LostTextTable.name) }) }
    let row = try await shared.stored(shared.row.id)
    #expect(row["attributes"]?["versions"]?["cells"]?.objectValue?.keys.sorted() == ["a", "b"])
    #expect(row["removed"]?["attributes"] == row["attributes"]?["versions"], "it says which cells were seen going")
  }

  @Test func shouldStartTheVersionsOfACopyAnew() async throws {
    let shared = try await SharedTable(2)
    let desk = shared.desks[0]
    let before = try await desk.workspace.read { try PageSnapshot.load(shared.page, in: $0) }
    try await shared.write("Monday 9", at: shared.cell("a"), on: 0)
    try await shared.write("Monday", at: shared.cell("a"), on: 0)
    try await shared.write("Lake at noon", at: shared.caption, on: 0)
    try await shared.write("Lake", at: shared.caption, on: 0)
    let after = try await desk.workspace.read { try PageSnapshot.load(shared.page, in: $0) }
    #expect(before == after && before?.digest == after?.digest, "a version is no part of what a page holds")
    let copy = try await desk.workspace.write { moment, transaction in
      let bundle = try IndexReads(transaction).bundle(of: [shared.page]).renamed { (moment.newID() as PageID).uuid }
      try BundleWriter.write(bundle, into: .workspace, at: moment, in: &transaction)
      return bundle.roots[0]
    }
    let (tree, original) = (try await desk.blocks(of: copy), try await desk.blocks(of: shared.page))
    #expect(original.attributeVersions.keys.count == 2 && tree.attributeVersions.isEmpty && tree.count == original.count)
  }

  @Test func shouldBringBackTheCellsOfAVersion() async throws {
    let shared = try await SharedTable(2)
    let desk = shared.desks[0]
    let version = try await VersionWrites(desk.workspace).save(shared.page, named: "Before")
    try await shared.write("Monday 9", at: shared.cell("a"), on: 0)
    try await shared.sync()
    _ = try await VersionWrites(desk.workspace).restore(version)
    try await shared.write("snow", at: shared.cell("b"), on: 1)
    try await shared.sync()
    #expect(try await shared.expectSame().isEmpty)
    #expect(try await shared.texts([shared.cell("a"), shared.cell("b")]) == ["Monday", "snow"])
  }

  /// Three devices fill and empty cells and captions, remove rows and columns, sync by pairs and settle at random. In the end they agree, and every text that nobody
  /// who saw it took away is on the page or was asked about.
  @Test func shouldLoseNoCellSilently() async throws {
    var generator = SeededGenerator(seed: 5)
    for round in 0..<12 {
      let shared = try await SharedTable(3)
      var asked = Set<String>()
      // What somebody wrote over or took away with the words before them.
      var dropped = Set<String>()
      var typed = Set<String>()
      func shown(_ index: Int, _ matches: (TextPlace) -> Bool = { _ in true }) async throws -> Set<String> {
        let tree = try await shared.desks[index].blocks(of: shared.page)
        return Set(
          tree.ordered.flatMap { id in
            ([.text(id), .caption(id)] + (tree[id]?.attributes.cells.keys.map { .cell(id, column: $0) } ?? [])).filter(matches).compactMap { tree.text(at: $0)?.plain }
          })
      }
      for step in 0..<18 {
        let index = Int.random(in: 0..<3, using: &generator)
        let desk = shared.desks[index]
        desk.advance(by: Double.random(in: 1..<30, using: &generator))
        let row = [shared.row.id, shared.other.id][Int.random(in: 0..<2, using: &generator)]
        let column = ["a", "b"][Int.random(in: 0..<2, using: &generator)]
        let exists = try await desk.blocks(of: shared.page).contains(row)
        switch Int.random(in: 0..<12, using: &generator) {
        case 0..<5 where exists:
          let place = Int.random(in: 0..<5, using: &generator) == 0 ? shared.caption : .cell(row, column: column)
          let text = Int.random(in: 0..<6, using: &generator) == 0 ? "" : "text \(step)"
          dropped.formUnion(try await shown(index) { $0 == place })
          if !text.isEmpty { typed.insert(text) }
          try await desk.edit(shared.page) { $0.setText(RichText(text), at: place) }
        case 5 where exists:
          dropped.formUnion(try await shown(index) { $0.block == row })
          try await desk.edit(shared.page) { $0.remove(row) }
        case 6 where exists:
          dropped.formUnion(try await shown(index) { if case .cell(_, column) = $0 { true } else { false } })
          try await desk.edit(shared.page) { tree in
            for row in [shared.row.id, shared.other.id] { tree.setText(.empty, at: .cell(row, column: column)) }
          }
        case 7:
          let conflicts = try await shared.conflicts(on: index)
          asked.formUnion(conflicts.map(\.kept.plain))
          let choice = ConflictChoice.allCases[Int.random(in: 0..<3, using: &generator)]
          dropped.formUnion(choice == .useKept ? conflicts.compactMap(\.current?.plain) : [])
          try await ConflictWrites(desk.workspace).resolve(conflicts.map(\.id), choice)
        default:
          let other = (index + Int.random(in: 1...2, using: &generator)) % 3
          try await desk.exchange(with: shared.desks[other])
          for device in [index, other] {
            if Bool.random(using: &generator) { try await ConflictKeeper(shared.desks[device].workspace).keep() }
            asked.formUnion(try await shared.conflicts(on: device).map(\.kept.plain))
          }
        }
      }
      try await shared.sync()
      asked.formUnion(try await shared.expectSame("round \(round)").map(\.kept.plain))
      let silent = typed.subtracting(asked).subtracting(try await shown(0)).subtracting(dropped)
      #expect(silent.isEmpty, "round \(round)")
      let written = try await shared.written()
      try await shared.sync()
      #expect(try await shared.written() == written, "round \(round) comes to rest")
    }
  }
}
