import FolioCore
import Observation

/// Which groups are folded away. The view remembers it, but a fold shows at once and also works where the view is locked.
@MainActor
@Observable
final class GroupFolds {
  private var changed: [RowGroup.Key: Bool] = [:]

  func isFolded(_ group: RowGroup) -> Bool { changed[group.key] ?? group.isHidden }

  func folded(_ groups: [RowGroup]) -> Set<RowGroup.Key> { Set(groups.lazy.filter(isFolded).map(\.key)) }

  func toggle(_ group: RowGroup, _ model: DatabaseModel) { set([group], folded: !isFolded(group), model) }

  func set(_ groups: [RowGroup], folded: Bool, _ model: DatabaseModel) {
    for group in groups { changed[group.key] = folded }
    if folded, let editing = model.editing, groups.contains(where: { $0.key == editing.group }) { model.editing = nil }
    guard !model.isLocked else { return }
    LayoutActions(model).setGroups(groups.map(\.key), hidden: folded)
  }

  /// Forgets what the view has taken over, so that a fold made on another device shows later.
  func settle(_ groups: [RowGroup]) {
    for group in groups where changed[group.key] == group.isHidden { changed[group.key] = nil }
  }
}
