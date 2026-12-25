import Foundation
import Observation

/// On iPad, SwiftUI never starts the tasks of a section's root that replaced a stack with a page pushed on it, so the section would load forever. A root that
/// is on screen but not running gets a new stack, which starts it.
@MainActor
@Observable
final class SectionRoots {
  static let settleTime: Duration = .milliseconds(300)
  private static let attempts = 10

  private(set) var stacks: [NovelSection: Int] = [:]
  @ObservationIgnored private var running: [NovelSection: Int] = [:]
  @ObservationIgnored private var watch: Task<Void, Never>?
  @ObservationIgnored private let settleTime: Duration

  init(settleTime: Duration = SectionRoots.settleTime) {
    self.settleTime = settleTime
  }

  func isRunning(_ section: NovelSection) -> Bool { running[section, default: 0] > 0 }

  func run(_ section: NovelSection) async {
    running[section, default: 0] += 1
    defer { running[section, default: 0] -= 1 }
    while !Task.isCancelled { try? await Task.sleep(for: .seconds(3_600)) }
  }

  func watch(_ section: NovelSection, while isShown: @escaping @MainActor () -> Bool) {
    watch?.cancel()
    watch = Task { [weak self, settleTime] in
      for _ in 0..<Self.attempts {
        try? await Task.sleep(for: settleTime)
        guard !Task.isCancelled, isShown(), let self, !isRunning(section) else { return }
        stacks[section, default: 0] += 1
      }
    }
  }
}
