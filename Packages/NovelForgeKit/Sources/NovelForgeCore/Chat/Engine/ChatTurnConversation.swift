import Foundation

struct ChatTurnConversation: Equatable, Sendable {
  struct Segment: Equatable, Sendable {
    let id: String
    let stableContext: String
    let sections: ChatHeldSections
  }

  static let maxSegmentTokens = 24_000

  let plain: [PromptMessage]
  let history: [PromptMessage]
  let segment: Segment?

  static func build(
    _ window: ChatConversationWindow, messages: [ChatWindowMessage], mode: ContentMode, keyed: Bool, playbook: String, exchanges: [UUID: ChatExchange]
  ) -> ChatTurnConversation {
    let opening = window.opening(for: mode)
    let plain = opening + messages.flatMap { window.render($0, for: mode) }
    guard keyed else { return ChatTurnConversation(plain: plain, history: plain, segment: nil) }
    let rows = messages.map { message in
      ChatExchangeRow(
        role: message.role, turn: message.role == .user ? message.record.id : message.record.answers,
        exchange: message.role == .assistant ? exchanges[message.record.id] : nil, message: message)
    }
    guard let held = ChatContextExchange.heldSegment(rows, through: window.watermark, playbook: playbook) else {
      return ChatTurnConversation(plain: plain, history: plain, segment: nil)
    }
    let history = opening + ChatContextExchange.replayWindow(rows, segment: held.id) { window.render($0.message, for: mode) }
    guard tokens(history) <= maxSegmentTokens else { return ChatTurnConversation(plain: plain, history: plain, segment: nil) }
    return ChatTurnConversation(plain: plain, history: history, segment: Segment(id: held.id, stableContext: held.stableContext, sections: held.sections))
  }

  static func tokens(_ messages: [PromptMessage]) -> Int {
    messages.reduce(0) { $0 + countTokens($1.text) }
  }
}
