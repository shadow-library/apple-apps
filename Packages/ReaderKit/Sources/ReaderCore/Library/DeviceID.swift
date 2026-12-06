import Foundation

public struct DeviceID: Hashable, Sendable {
  public let id: UUID
  public let name: String

  public init(id: UUID, name: String) {
    self.id = id
    self.name = name
  }
}

public typealias LibraryClock = @Sendable () -> Date

extension Date {
  var epochMillis: Int64 { Int64((timeIntervalSince1970 * 1000).rounded()) }
}
