import Foundation
import NovelForgeCore

nonisolated struct ChatPassageChip: Identifiable, Equatable, Sendable {
  static let limit = 10
  static let commentLimit = 2000

  let passage: ChatTurnPassage
  let firstParagraph: Int
  let lastParagraph: Int
  var isStale = false

  init(_ source: ChatPassageSource, _ selection: ChatPassageSelection, comment: String) {
    passage = source.passage(selection, comment: comment)
    firstParagraph = selection.firstParagraph
    lastParagraph = selection.lastParagraph
  }

  var id: String { Self.id(of: passage) }

  static func id(of passage: ChatTurnPassage) -> String {
    "\(passage.draftId):\(passage.start):\(passage.end)"
  }
}
