import Foundation
import ShadowCore

/// The fixed workspaces UI tests launch into. Each is written at one fixed instant and under ids derived from names, so that a seed holds the same records on every
/// run and a flow, which cannot import this module, can work out the id of anything in it.
public enum FolioUITestScenario: String, CaseIterable, Sendable {
  /// Nothing written, and where the workspace is kept still to be chosen.
  case onboarding
  /// Nothing written, the choice made.
  case empty
  /// A household's workspace with every kind of thing in it, small enough to know by heart.
  case workspace
  /// A thousand pages and folders, one long page and a database of two thousand rows, for scrolling and search.
  case large
  /// One long page of blocks of very different heights, for going to a place far down and coming back.
  case uneven

  static let idDomain = "\(FolioCore.identifier).uitest"

  /// 2026-06-15T08:00:00Z, a Monday morning. A flow launches with this clock in `timeZone`: with a later one the page in the trash has expired, and upkeep deletes it.
  public static let now = Date(timeIntervalSince1970: 1_781_510_400)

  public static var timeZone: TimeZone {
    guard let zone = TimeZone(identifier: "Europe/Berlin") else { preconditionFailure("Europe/Berlin is an IANA zone") }
    return zone
  }

  static var today: CivilDate { CivilDate(now, in: timeZone) }

  /// The id of a page, row, block, property or other record by its key: `derivedID("com.shadow.library.foliocore.uitest", "<scenario>.<kind>.<key>")`, with the
  /// scenario's raw value and the kind's stored name, such as `workspace.fo_page.home`.
  public func id<Scope>(_ key: String) -> FolioID<Scope> { FolioID(derivedID(Self.idDomain, "\(rawValue).\(Scope.kind.rawValue).\(key)")) }
}
