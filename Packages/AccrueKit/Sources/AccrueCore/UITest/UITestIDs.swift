import Foundation
import ShadowCore

/// Every id a scenario writes, derived from its name, so two seeds write the same vault.
struct UITestIDs: Sendable {
  static let domain = "com.shadow.library.accruecore.uitest"

  let scenario: String

  func record(_ purpose: AccrueUITestRecord, _ key: String) -> UUID {
    derivedID("\(Self.domain).\(purpose.rawValue)", "\(scenario).\(key)")
  }
}
