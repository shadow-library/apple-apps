import Foundation
import Observation

@MainActor
@Observable
final class JournalDraft {
  var text = ""
  var mood: Int?
  private(set) var pendingLeave: (() -> Void)?

  var hasUnsavedText: Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
  var isLeaveRequested: Bool { pendingLeave != nil }

  func clear() {
    text = ""
    mood = nil
  }

  func requestLeave(_ proceed: @escaping () -> Void) {
    pendingLeave = proceed
  }

  func proceedLeave() {
    let proceed = pendingLeave
    pendingLeave = nil
    proceed?()
  }

  func cancelLeave() {
    pendingLeave = nil
  }
}
