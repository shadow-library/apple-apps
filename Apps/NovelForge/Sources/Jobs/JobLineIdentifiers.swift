import Foundation
import NovelForgeCore

extension ChapterJobLine {
  func identifier(_ action: Action, on screen: ChapterAccessibilityID.JobLineScreen) -> String {
    ChapterAccessibilityID.jobLineAction(Self.element(action), line: row, on: screen)
  }

  func pendingIdentifier(_ action: Action, chapter: Int) -> String {
    PendingAccessibilityID.jobLineAction(Self.element(action), line: row, chapter: chapter)
  }

  private var row: String { ChapterAccessibilityID.jobLine(kind: kind.rawValue, review: reviewKind?.rawValue) }

  private static func element(_ action: Action) -> ChapterAccessibilityID.JobLineAction {
    switch action {
    case .cancel: .cancel
    case .runHere: .runHere
    case .resume: .resume
    case .allow: .allow
    case .tryAgain: .tryAgain
    case .retryRead: .readAgain
    }
  }
}
