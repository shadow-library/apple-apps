import FolioCore
import ShadowAppShell
import SwiftUI

/// How a database is shown.
nonisolated enum DatabaseStyle: Hashable {
  /// The database's own page.
  case page
  /// In the text of another page: a bounded number of rows of the view the block names, and a way to the database's own page.
  case inline(ViewID?)
}

/// A cell on screen. A row can stand in several groups at once, so the group is part of the place.
nonisolated struct CellPlace: Hashable {
  var row: PageID
  var field: FieldKey
  var group: RowGroup.Key?
}

/// Where a value is shown, which decides how much of it there is room for.
nonisolated enum CellStyle: Hashable {
  /// One line in a grid, or as many as it needs when the view wraps its cells.
  case table(wraps: Bool)
  /// On a card or at the end of a list line: small, without its property's name.
  case card
  /// In the properties of a row's page: everything, with links that open.
  case panel
}

/// How the owner left a cell that was being edited.
nonisolated enum CellExit: Hashable {
  /// Return, a click elsewhere, or a picker that closed.
  case done
  /// Tab and Shift-Tab.
  case next, previous
  /// Escape: nothing was changed.
  case cancelled
}

/// The layouts, each over the same model. The database's own area shows the one the view asks for.
struct DatabaseLayoutView: View {
  let model: DatabaseModel
  let snapshot: DatabaseSnapshot

  var body: some View {
    switch snapshot.layout {
    case .table: DatabaseTableLayout(model: model, snapshot: snapshot)
    case .board: DatabaseBoardLayout(model: model, snapshot: snapshot)
    case .list: DatabaseListLayout(model: model, snapshot: snapshot)
    case .gallery: DatabaseGalleryLayout(model: model, snapshot: snapshot)
    case .calendar: DatabaseCalendarLayout(model: model, snapshot: snapshot)
    case .timeline: DatabaseTimelineLayout(model: model, snapshot: snapshot)
    }
  }
}
