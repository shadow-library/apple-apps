import FolioCore
import Foundation
import Testing

@testable import Folio

@Suite("Lists of a database", TestTimeLimit.quick)
struct DatabaseListTests {
  @Test("should move one step and stop at the ends")
  func shouldStep() {
    let ids = ["a", "b", "c"]
    #expect(ListStep.spot(of: "b", by: -1, in: ids) == .before("a"))
    #expect(ListStep.spot(of: "b", by: 1, in: ids) == .after("c"))
    #expect(ListStep.spot(of: "a", by: -1, in: ids) == nil)
    #expect(ListStep.spot(of: "z", by: 1, in: ids) == nil)
  }

  @Test("should read a drag in a list as a place beside a row that stays")
  func shouldReadDrags() {
    let ids = ["a", "b", "c"]
    #expect(ListStep.spot(moving: [0], to: 2, in: ids)?.spot == .before("c"))
    #expect(ListStep.spot(moving: [0], to: 3, in: ids)?.spot == .last)
    #expect(ListStep.spot(moving: [2], to: 0, in: ids)?.spot == .before("a"))
    #expect(ListStep.spot(moving: [1], to: 1, in: ids) == nil)
    #expect(ListStep.spot(moving: [1], to: 2, in: ids) == nil)
  }

  @Test("should show a neighbor in place of what goes")
  func shouldFindNeighbors() {
    #expect(ListStep.neighbor(of: "a", in: ["a", "b"]) == "b")
    #expect(ListStep.neighbor(of: "b", in: ["a", "b"]) == "a")
    #expect(ListStep.neighbor(of: "a", in: ["a"]) == nil)
  }

  @Test("should offer a new choice only for a name the list lacks")
  func shouldOfferNewChoices() {
    #expect(NewChoice.name("  Very   late ", among: ["Late"]) == "Very late")
    #expect(NewChoice.name("LATE", among: ["Late"]) == nil)
    #expect(NewChoice.name("cafe", among: ["Café"]) == nil)
    #expect(NewChoice.name("  ", among: []) == nil)
    #expect(NewChoice.matches("In progress", "pro in"))
    #expect(!NewChoice.matches("In progress", "done"))
  }

  @Test("should find a place counted in UTF-16 and none inside a character")
  func shouldFindPlaces() throws {
    let text = "a👍b"
    #expect(FormulaPlace.indices(3..<4, in: text).map { String(text[$0]) } == "b")
    #expect(FormulaPlace.indices(2..<3, in: text) == nil)
    #expect(FormulaPlace.indices(0..<5, in: text) == nil)
    #expect(FormulaPlace.indices(4..<4, in: text) != nil)
  }

  @Test("should remember the view of each database and forget the oldest")
  func shouldRememberViews() throws {
    let name = "com.shadow.apps.folio.tests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    let memory = ViewMemory(defaults)
    let (first, view, other) = (PageID(UUID()), ViewID(UUID()), ViewID(UUID()))
    memory.remember(view, of: first)
    memory.remember(other, of: first)
    #expect(memory.view(of: first) == other)
    for _ in 0..<ViewMemory.capacity { memory.remember(view, of: PageID(UUID())) }
    #expect(memory.view(of: first) == nil)
  }

  @Test("should carry a dragged view or property across the pasteboard")
  func shouldCarryItems() throws {
    for item in [DatabaseItem.view(ViewID(UUID())), .property(PropertyID(UUID()))] {
      #expect(try JSONDecoder().decode(DatabaseItem.self, from: JSONEncoder().encode(item)) == item)
    }
    #expect(throws: DecodingError.self) { try JSONDecoder().decode(DatabaseItem.self, from: Data(#""view/nothing""#.utf8)) }
  }
}
