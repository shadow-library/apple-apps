import Foundation
import NovelForgeCore

extension ChatNovelModel {
  func saveMode(_ mode: ChatSessionMode, of session: UUID) async -> Bool {
    do {
      try await context.store.setChatSessionMode(session, novel: context.novel, mode: mode)
      return true
    } catch {
      failure = ActionFailure(error: ChatErrors.presented(error))
      return false
    }
  }
}
