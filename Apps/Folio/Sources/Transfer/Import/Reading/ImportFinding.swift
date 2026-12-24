import FolioCore
import Foundation

/// What does not come along as it is, all of one kind together.
nonisolated struct ImportFinding: Identifiable, Equatable, Sendable {
  enum Kind: Hashable, Sendable {
    case warning(ImportWarning.Kind)
    /// A backup of a whole workspace among other files.
    case backupAside
    /// A file of this app that cannot be read, among others that can.
    case pagesUnreadable
    /// Attachments that a file of this app lists without holding them, or that could not be read while importing.
    case attachmentAbsent
  }

  enum Weight: Int, CaseIterable, Comparable, Sendable {
    case lost, changed, passedOver

    static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
  }

  struct Place: Hashable, Sendable {
    /// A path among the files, or the title of a page or database without a file of its own.
    let file: String
    /// The name of a column, an address or whatever else says where in the file.
    var detail = ""
    var count = 1
  }

  let kind: Kind
  private(set) var places: [Place]

  var id: Kind { kind }
  var count: Int { places.reduce(0) { $0 + $1.count } }
  var weight: Weight { Self.weight(of: kind) }

  init(_ kind: Kind, _ places: [Place]) {
    self.kind = kind
    self.places = places
  }

  /// What is lost first, then what is changed, and what nobody will miss last.
  static func grouped(_ warnings: [ImportWarning], and others: [ImportFinding] = []) -> [ImportFinding] {
    var places = [Kind: [Place]]()
    var order = [Kind]()
    func add(_ kind: Kind, _ more: [Place]) {
      guard !more.isEmpty else { return }
      if places[kind] == nil { order.append(kind) }
      places[kind, default: []] += more
    }
    for warning in warnings { add(.warning(warning.kind), [Place(file: warning.file, detail: warning.detail, count: warning.count)]) }
    for other in others { add(other.kind, other.places) }
    return order.map { ImportFinding($0, places[$0] ?? []) }.enumerated().sorted { ($0.element.weight, $0.offset) < ($1.element.weight, $1.offset) }.map(\.element)
  }

  private static func weight(of kind: Kind) -> Weight {
    switch kind {
    case .backupAside, .pagesUnreadable, .attachmentAbsent: .lost
    case .warning(let kind):
      switch kind {
      case .unreadableFile, .fileTooLarge, .attachmentTooLarge, .missingPage, .unsafePath, .tooDeep, .attachmentMissing, .unsupportedBlock, .tagLeftOut, .changesIgnored,
        .detailsLost:
        .lost
      case .movedUp, .linkTargetMissing, .remotePicture, .equationAsCode, .valuesAsText, .computedValues, .relationAsText, .unclearDates, .unclearRows, .viewsNotIncluded,
        .recordUnreadable:
        .changed
      case .skippedFile, .hiddenFile: .passedOver
      }
    }
  }
}
