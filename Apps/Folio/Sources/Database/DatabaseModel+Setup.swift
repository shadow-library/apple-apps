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

  func setLocked(_ isLocked: Bool) {
    let (database, workspace) = (database, services.workspace)
    window.perform(DatabaseErrors.headline) { try await PageWrites(workspace).setLocked(isLocked, database) }
  }

  /// For the whole workspace, since a week starts on one day everywhere.
  func setWeekStart(_ day: Int) {
    let workspace = services.workspace
    window.perform(DatabaseErrors.headline) { try await WorkspaceSettings(workspace).update { $0.weekStart = day } }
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

  /// Also takes the search and the filter on trial away, for a list that shows nothing.
  func clearFilters() {
    query.search = ""
    query.quickFilter = nil
    if view?.filter != nil, !isLocked { setFilter(nil) }
  }

  private func sayDeleted(_ name: String, _ restore: @escaping @MainActor (DatabaseWrites) async throws -> Void) {
    let undo = ShadowToastButton(LocalizedStringResource("Undo", table: "Database"), identifier: DatabaseAccessibilityID.undo) { [self] in configure(restore) }
    window.say(LocalizedStringResource("“\(name)” deleted", table: "Database"), systemImage: "trash", action: undo)
  }
}
