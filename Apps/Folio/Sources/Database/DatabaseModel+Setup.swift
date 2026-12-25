import FolioCore
import Foundation
import ShadowDesignSystem

/// Changes to how the database is set up. What is deleted can be brought back from the message that says so.
extension DatabaseModel {
  func addView(_ layout: ViewLayout) {
    configure { [self, database] writes in
      let view = try await writes.addView("", layout, to: database)
      show(view)
    }
  }

  func duplicateView(_ view: ViewID) {
    configure { [self] writes in
      let copy = try await writes.duplicateView(view)
      show(copy)
    }
  }

  func deleteView(_ view: ViewRecord) {
    let isShown = view.id == self.view?.id
    let next = snapshot.flatMap { snapshot in ListStep.neighbor(of: view.id, in: snapshot.views.map(\.id)) }
    configure { [self] writes in
      try await writes.deleteView(view.id)
      if isShown, let next { show(next) }
      sayDeleted(DatabaseWords.name(of: view)) { [self] writes in
        try await writes.restoreView(view.id)
        if isShown { show(view.id) }
      }
    }
  }

  func moveView(_ view: ViewID, by step: Int) {
    guard let views = snapshot?.views.map(\.id), let spot = ListStep.spot(of: view, by: step, in: views) else { return }
    configure { writes in try await writes.moveView(view, to: spot) }
  }

  func deleteProperty(_ property: PropertyID, named name: String, withOtherSide: Bool = false) {
    configure { [self] writes in
      try await writes.deleteProperty(property, withOtherSide: withOtherSide)
      sayDeleted(name) { writes in try await writes.restoreProperty(property) }
    }
  }

  func deleteOption(_ option: OptionRecord) {
    configure { [self] writes in
      try await writes.deleteOption(option.id)
      sayDeleted(option.name) { writes in try await writes.restoreOption(option.id) }
    }
  }

  /// Brings back what was deleted, both sides of a relation together, and shows a view like one that was added.
  func restore(_ item: DeletedDatabaseParts.Item) {
    let name = DeletedPartWords.name(of: item.part)
    switch item.part {
    case .property(let property):
      configure { [self] writes in
        let restored = try await writes.restoreProperty(property.id, withOtherSide: true)
        sayRestored(name, as: restored.first?.name) { writes in try await writes.deleteProperty(property.id, withOtherSide: restored.count > 1) }
      }
    case .option(let option, _):
      configure { [self] writes in
        let restored = try await writes.restoreOption(option.id)
        sayRestored(name, as: restored.name) { writes in try await writes.deleteOption(option.id) }
      }
    case .view(let view):
      let shown = snapshot?.views.isEmpty == false ? self.view?.id : nil
      configure { [self] writes in
        try await writes.restoreView(view.id)
        show(view.id)
        guard let shown else { return sayRestored(name, undo: nil) }
        sayRestored(name) { [self] writes in
          let isShown = view.id == self.view?.id
          try await writes.deleteView(view.id)
          if isShown { show(shown) }
        }
      }
    }
  }

  func setLocked(_ isLocked: Bool) {
    let (database, workspace) = (database, services.workspace)
    window.perform(DatabaseErrors.headline) { try await PageWrites(workspace).setLocked(isLocked, database) }
  }

  /// For the whole workspace, since a week starts on one day everywhere.
  func setWeekStart(_ day: Int) {
    let workspace = services.workspace
    window.perform(DatabaseErrors.headline) { try await WorkspaceSettings(workspace).update { $0.weekStart = day } }
  }

  func setLayout(_ layout: ViewLayout) {
    guard let view = view?.id else { return }
    configure { writes in try await writes.setLayout(layout, of: view) }
  }

  /// Which groups are hidden belongs to the field they are made by; how dates are taken together stays.
  func setGrouping(by field: FieldKey?) {
    guard let view, field != view.grouping?.field else { return }
    let rule = field.map { field in (view.grouping ?? snapshot?.grouping)?.moved(to: field) ?? GroupingRule(field) }
    configure { writes in try await writes.setGrouping(rule, of: view.id) }
  }

  /// A rule of a newer version cannot be edited in parts, and what a board shows in its place is not the owner's.
  func editGrouping(_ change: (inout GroupingRule) -> Void) {
    guard let view, var rule = view.grouping?.field.isUnknown == true ? nil : snapshot?.grouping else { return }
    change(&rule)
    configure { [rule] writes in try await writes.setGrouping(rule, of: view.id) }
  }

  func setColumns(_ fields: [FieldKey], visible: Bool) {
    guard let view = view?.id else { return }
    configure { writes in try await writes.setColumns(fields, visible: visible, of: view) }
  }

  func moveColumn(_ field: FieldKey, to spot: ListSpot<FieldKey>) {
    guard let view = view?.id else { return }
    configure { writes in try await writes.moveColumn(field, to: spot, in: view) }
  }

  func setCalculation(_ function: RollupFunction?, of field: FieldKey) {
    guard let view = view?.id else { return }
    configure { writes in try await writes.setCalculation(function, of: field, in: view) }
  }

  func setSorts(_ sorts: [SortRule]) {
    guard let view = view?.id else { return }
    configure { writes in try await writes.setSorts(sorts, of: view) }
  }

  func setFilter(_ filter: FilterNode?) {
    guard let view = view?.id else { return }
    configure { writes in try await writes.setFilter(filter, of: view) }
  }

  func editOptions(_ change: @escaping @Sendable (inout ViewOptions) -> Void) {
    guard let view = view?.id else { return }
    configure { writes in try await writes.editOptions(of: view, change) }
  }

  /// Also takes the search and the filter on trial away, for a list that shows nothing. What this version cannot ask hides no row and stays.
  func clearFilters() {
    query.search = ""
    query.quickFilter = nil
    guard let filter = view?.filter, !filter.conditions.isEmpty, !isLocked else { return }
    setFilter(filter.unknownPart)
  }

  /// Takes away the order that is shown, and leaves what only a newer version can sort by.
  func clearSorts() {
    guard let sorts = view?.sorts, sorts.contains(where: { !$0.field.isUnknown }) else { return }
    setSorts(sorts.filter(\.field.isUnknown))
  }

  private func sayDeleted(_ name: String, _ restore: @escaping @MainActor (DatabaseWrites) async throws -> Void) {
    window.say(LocalizedStringResource("“\(name)” deleted", table: "Database"), systemImage: "trash", action: undoButton(restore))
  }

  /// A name that another part has taken meanwhile comes back with a number.
  private func sayRestored(_ name: String, as new: String? = nil, undo: (@MainActor (DatabaseWrites) async throws -> Void)?) {
    let message =
      if let new, !new.isEmpty, new != name { LocalizedStringResource("“\(name)” restored as “\(new)”", table: "Database") } else {
        LocalizedStringResource("“\(name)” restored", table: "Database")
      }
    // What another device deleted meanwhile, or what went with it, needs no more undoing.
    let action = undo.map { undo in
      undoButton { writes in
        do { try await undo(writes) } catch let error as FolioError where error.reason == .absent { return }
      }
    }
    window.say(message, systemImage: "arrow.uturn.backward", action: action)
  }

  private func undoButton(_ undo: @escaping @MainActor (DatabaseWrites) async throws -> Void) -> ShadowToastButton {
    ShadowToastButton(LocalizedStringResource("Undo", table: "Database"), identifier: DatabaseAccessibilityID.undo) { [self] in configure(undo) }
  }
}
