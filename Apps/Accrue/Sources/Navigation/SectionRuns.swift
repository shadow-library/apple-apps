import SwiftUI

/// What a sidebar section's root observes, for as long as the section is on screen. A split view replaces a detail stack that has a page pushed without
/// reliably reporting that the new root appeared, so a root that waited for its own appearance could stay on its spinner.
@MainActor
final class SectionRuns {
  private var tasks: [UUID: Task<Void, Never>] = [:]

  func start(_ id: UUID, _ run: @escaping @MainActor () async -> Void) {
    tasks[id]?.cancel()
    tasks[id] = Task { await run() }
  }

  deinit {
    for task in tasks.values { task.cancel() }
  }
}

extension EnvironmentValues {
  /// Set only on a sidebar section's root; a pushed page and a tab's root run with their appearance.
  @Entry var sectionRuns: SectionRuns?
}

extension View {
  /// `run` must capture the models it runs and not the view, whose environment keeps the section's runs alive.
  func sectionTask(id: some Equatable & Sendable = 0, _ run: @escaping @MainActor () async -> Void) -> some View {
    modifier(SectionTask(id: id, run: run))
  }
}

private struct SectionTask<ID: Equatable & Sendable>: ViewModifier {
  let id: ID
  let run: @MainActor () async -> Void
  @State private var key = UUID()
  @Environment(\.sectionRuns) private var section

  func body(content: Content) -> some View {
    if let section {
      content.onChange(of: id, initial: true) { section.start(key, run) }
    } else {
      content.task(id: id) { await run() }
    }
  }
}

/// Which of a model's runs is the latest: a screen can start its run again before the cancelled one has unwound, and only the latest may stop its feeds.
struct LatestRun {
  private var latest = 0

  mutating func begin() -> Int {
    latest += 1
    return latest
  }

  func isLatest(_ run: Int) -> Bool { run == latest }
}
