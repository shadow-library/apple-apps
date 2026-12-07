import Foundation
import ShadowText

public enum TurnStreamEventName: String, Sendable, CaseIterable {
  case user
  case lookup
  case delta
  case change
  case reset
  case done
  case error

  public var isTerminal: Bool { self == .done || self == .error }
}

public enum TurnStreamEvent: Sendable, Equatable {
  /// The author's message, saved before the model is called.
  case user(message: UUID)
  case lookup(TurnLookupEvent)
  /// Never empty.
  case delta(String)
  case change(TurnChangeEvent)
  case reset
  /// The reply, appended with everything the turn applied and carded.
  case done(reply: UUID)
  case error(TurnFailure)

  public var name: TurnStreamEventName {
    switch self {
    case .user: .user
    case .lookup: .lookup
    case .delta: .delta
    case .change: .change
    case .reset: .reset
    case .done: .done
    case .error: .error
    }
  }
}

public enum TurnLookupStatus: String, Sendable {
  case running
  case ok
  case error
}

public struct TurnLookupEvent: Sendable, Equatable {
  public let round: Int
  public let tool: String
  let args: OrderedJSONObject
  public let status: TurnLookupStatus

  init(round: Int, tool: String, args: OrderedJSONObject, status: TurnLookupStatus) {
    self.round = round
    self.tool = tool
    self.args = args
    self.status = status
  }

  /// The arguments the model sent, as JSON text in their JavaScript key order.
  public var argumentsJSON: String { OrderedJSON.object(args).jsonText }
}

public enum TurnChangeGroup: String, Sendable, CaseIterable {
  case premise
  case pages
  case people
  case places
  case power
  case threads
  case other
}

public struct TurnChangeEvent: Sendable, Equatable {
  public let index: Int
  public let op: String
  public let label: String
  public let group: TurnChangeGroup

  public init(index: Int, op: String, label: String, group: TurnChangeGroup) {
    self.index = index
    self.op = op
    self.label = label
    self.group = group
  }
}

public struct TurnFailure: Sendable, Equatable {
  public let code: String
  public let message: String

  public init(code: String, message: String) {
    self.code = code
    self.message = message
  }
}
