import Foundation
import ReaderCore

#if canImport(UIKit)
  import UIKit
#endif

/// This device as reading progress names it: a random id kept in this device's defaults, never synced on its own, and the kind of device rather than the
/// name its owner gave it, so a synced progress row never carries a person's name.
enum ReaderDevice {
  static let idKey = "com.shadow.apps.reader.device.id"

  static func identity(in defaults: UserDefaults) -> DeviceID {
    DeviceID(id: id(in: defaults), name: kind)
  }

  static func id(in defaults: UserDefaults, make: () -> UUID = { UUID() }) -> UUID {
    if let stored = defaults.string(forKey: idKey).flatMap(UUID.init(uuidString:)) { return stored }
    let made = make()
    defaults.set(made.uuidString, forKey: idKey)
    return made
  }

  static var kind: String {
    #if canImport(UIKit)
      UIDevice.current.model
    #else
      "Mac"
    #endif
  }
}
