import FolioCore
import SwiftUI

/// Which parts of a view hold something only a newer version can read, as far as the layout that is shown has a use for them. Each has a place among the view's options.
nonisolated struct NewerParts: Equatable {
  enum Part: Hashable {
    case icon, layout, properties, filters, sorts, groups
  }

  let parts: Set<Part>

  init(of view: ViewRecord) {
    let layout = view.layout.known ?? .table
    let unknown = view.unknownParts
    var parts = Set<Part>()
    if view.options.hasUnknownIcon { parts.insert(.icon) }
    if view.layout.known == nil || Self.settings(of: view.options, in: layout) { parts.insert(.layout) }
    if unknown.contains(.columns) || layout.calculates && unknown.contains(.calculations) { parts.insert(.properties) }
    if unknown.contains(.filter) { parts.insert(.filters) }
    if unknown.contains(.sorts) { parts.insert(.sorts) }
    if layout.groupsRows, unknown.contains(.grouping) { parts.insert(.groups) }
    self.parts = parts
  }

  /// Whether one of the settings that belong to a layout is a newer version's.
  static func settings(of options: ViewOptions, in layout: ViewLayout) -> Bool {
    let (date, end) = (options.dateField?.isUnknown == true, options.endField?.isUnknown == true)
    return switch layout {
    case .table, .list: false
    case .board, .gallery: options.hasUnknownCardSize || options.hasUnknownPreview
    case .calendar: date
    case .timeline: date || end || options.hasUnknownTimelineScale
    }
  }

  /// What the rows on screen would not tell: a filter and an order are named above them already.
  var isShownNowhereElse: Bool { !parts.isSubset(of: [.filters, .sorts, .icon]) }

  func value(_ part: Part, or value: Text?) -> Text? { parts.contains(part) ? Text(NewerVersion.name) : value }
}
