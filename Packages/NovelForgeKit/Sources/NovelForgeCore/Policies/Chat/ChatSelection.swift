import ShadowText

let chatTurnGraph = "chat-turn"

let defaultCostTier = CostTier.balanced

struct ChatSelection: Equatable, Sendable {
  var contentMode: ContentMode
  var costTier: CostTier
}

struct ChatSelectionOverride: Equatable, Sendable {
  var contentMode: ContentMode?
  var costTier: CostTier?

  init(contentMode: ContentMode? = nil, costTier: CostTier? = nil) {
    self.contentMode = contentMode
    self.costTier = costTier
  }
}

struct ChatProjectConfig: Equatable, Sendable {
  var contentMode: ContentMode?
  var costTier: CostTier?

  init(contentMode: ContentMode? = nil, costTier: CostTier? = nil) {
    self.contentMode = contentMode
    self.costTier = costTier
  }
}

struct StoredChatSelection: Equatable, Sendable {
  var contentMode: ContentMode?
  var costTier: CostTier?
}

func chatSelection(_ turn: ChatSelectionOverride, project: ChatProjectConfig? = nil) -> ChatSelection {
  let projectMode: ContentMode = project?.contentMode == .unrestricted ? .unrestricted : .standard
  return ChatSelection(contentMode: turn.contentMode ?? projectMode, costTier: turn.costTier ?? project?.costTier ?? defaultCostTier)
}

func storedChatSelection(costTier: String?, contentMode: String?) -> StoredChatSelection {
  StoredChatSelection(
    contentMode: contentMode.flatMap { text in ContentMode.allCases.first { $0.rawValue.jsEquals(text) } },
    costTier: costTier.flatMap { text in CostTier.allCases.first { $0.rawValue.jsEquals(text) } }
  )
}
