import FolioCore
import Testing

@testable import Folio

@Suite("Editing filters", TestTimeLimit.quick)
struct FilterDraftTests {
  private let done = FilterCondition(.title, .contains, .text("done"))
  private let late = FilterCondition(.created, .before, .relativeDay(.today))
  private let tagged = FilterCondition(.tags, .isNotEmpty)

  @Test("should give back the filter it was made from")
  func shouldKeepFilters() {
    let filter = FilterNode.any([.condition(done), .all([.condition(late), .any([.condition(tagged)])])])
    #expect(FilterDraft(filter).node == filter)
    #expect(FilterDraft(nil).node == nil)
    #expect(FilterDraft(.condition(done)).node == .all([.condition(done)]))
    #expect(FilterDraft(.all([])).node == nil)
  }

  @Test("should drop a group with its last condition")
  func shouldPruneEmptyGroups() throws {
    var draft = FilterDraft()
    draft.add(done, to: nil)
    draft.addGroup(with: late, to: nil)
    let group = try #require(draft.root.items.last)
    guard case .group(let inner) = group.content else {
      Issue.record("expected a group")
      return
    }
    #expect(!inner.matchesAll)
    draft.remove(try #require(inner.items.first).id)
    #expect(draft.node == .all([.condition(done)]))
  }

  @Test("should move, copy and change a condition inside its group")
  func shouldEditConditions() throws {
    var draft = FilterDraft(.all([.condition(done), .condition(late)]))
    let first = try #require(draft.root.items.first).id
    draft.move(first, by: 1)
    #expect(draft.node == .all([.condition(late), .condition(done)]))
    draft.move(first, by: 1)
    #expect(draft.node == .all([.condition(late), .condition(done)]))
    draft.duplicate(first)
    draft.update(first) { $0.operand = .text("open") }
    #expect(draft.node == .all([.condition(late), .condition(FilterCondition(.title, .contains, .text("open"))), .condition(done)]))
    #expect(Set(draft.root.items.map(\.id)).count == 3)
  }

  @Test("should ask for a filter on trial on top of the view's own")
  func shouldJoinFilters() {
    var either = FilterDraft(.any([.condition(done), .condition(late)]))
    either.join(FilterDraft(.all([.condition(tagged)])).root)
    #expect(either.node == .all([.any([.condition(done), .condition(late)]), .condition(tagged)]))
    var both = FilterDraft(.all([.condition(done)]))
    both.join(FilterDraft(.any([.condition(late), .condition(tagged)])).root)
    #expect(both.node == .all([.condition(done), .any([.condition(late), .condition(tagged)])]))
  }

  @Test("should keep the comparison and its value only where the new property understands them")
  func shouldChangeFields() {
    var condition = FilterCondition(.title, .contains, .text("a"))
    ConditionChange.setField(.created, shape: .date, offered: FilterOperator.offered(for: ValueShape.date), of: &condition)
    #expect(condition.field == .created)
    #expect(FilterOperator.offered(for: ValueShape.date).contains(condition.comparison))
    #expect(condition.operand != .text("a"))
    var dated = FilterCondition(.created, .before, .relativeDay(.tomorrow))
    ConditionChange.setComparison(.after, shape: .date, of: &dated)
    #expect(dated.operand == .relativeDay(.tomorrow))
    ConditionChange.setComparison(.within, shape: .date, of: &dated)
    #expect(dated.operand == .span(.thisWeek))
    ConditionChange.setComparison(.isEmpty, shape: .date, of: &dated)
    #expect(dated.operand == .none)
  }

  @Test("should start a condition with something its comparison understands", arguments: ValueShape.allCases)
  func shouldStartConditions(shape: ValueShape) {
    let offered = FilterOperator.offered(for: shape)
    let condition = ConditionChange.new(for: .title, shape: shape, offered: offered)
    #expect(offered.isEmpty || offered.contains(condition.comparison))
  }

  @Test("should take one part out of a filter")
  func shouldRemoveParts() {
    let filter = FilterNode.all([.condition(done), .condition(late)])
    #expect(FilterParts.of(filter).count == 2)
    #expect(FilterParts.removing(0, from: filter) == .all([.condition(late)]))
    #expect(FilterParts.removing(0, from: .all([.condition(late)])) == nil)
    #expect(FilterParts.removing(5, from: filter) == filter)
    let either = FilterNode.any([.condition(done), .condition(late)])
    #expect(FilterParts.of(either) == [either])
    #expect(FilterParts.removing(0, from: either) == nil)
  }
}
