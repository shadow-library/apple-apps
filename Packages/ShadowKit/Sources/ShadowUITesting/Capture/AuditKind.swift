import Foundation

/// `XCUIAccessibilityAuditType` declares its platform-specific members only on their platform, so issues are named by raw bit.
enum AuditKind {
  static func name(rawValue: UInt64) -> String {
    switch rawValue {
    case 1 << 0: "contrast"
    case 1 << 1: "element-detection"
    case 1 << 2: "hit-region"
    case 1 << 3: "sufficient-element-description"
    case 1 << 16: "dynamic-type"
    case 1 << 17: "text-clipped"
    case 1 << 18: "trait"
    case 1 << 32: "action"
    case 1 << 33: "parent-child"
    default: "other"
    }
  }
}
