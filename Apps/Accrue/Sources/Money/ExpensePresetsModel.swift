import AccrueCore
import Foundation
import Observation
import ShadowAppShell
import ShadowStore

@MainActor
@Observable
final class ExpensePresetsModel {
  let presets = MoneyFeed<[ExpensePresetEntry]>()
  private(set) var isWriting = false
  private(set) var failure: PresentedError?
  @ObservationIgnored let context: AccrueScreenContext
  @ObservationIgnored private var runs = LatestRun()

  init(context: AccrueScreenContext) {
    self.context = context
  }

  var canAdd: Bool { presets.state.value.map { $0.count < ExpensePresetEdits.maximumPresets } ?? false }

  func run() async {
    let run = runs.begin()
    defer { if runs.isLatest(run) { presets.stop() } }
    await presets.consume(ExpensePresetReads.observe(in: context.store))
  }

  @discardableResult
  func move(from sources: IndexSet, to destination: Int) async -> Bool {
    guard sources.count == 1, let source = sources.first, let listed = presets.state.value?.map(\.id), listed.indices.contains(source) else { return false }
    let id = listed[source]
    let previous = GoalsModel.previous(of: source, to: destination, in: listed)
    guard previous != (source > 0 ? listed[source - 1] : nil) else { return false }
    return await perform { transaction in _ = try ExpensePresetEdits.reorder(id, after: previous, in: &transaction) }
  }

  @discardableResult
  func delete(_ id: UUID) async -> Bool {
    await perform { transaction in try ExpensePresetEdits.delete(id, in: &transaction) }
  }

  private func perform(_ body: @escaping @Sendable (inout WriteTransaction) throws -> Void) async -> Bool {
    guard !isWriting else { return false }
    isWriting = true
    failure = nil
    defer { isWriting = false }
    do {
      try await context.writer.write { _, transaction in try body(&transaction) }
      return true
    } catch {
      failure = WritingErrors.presented(error)
      return false
    }
  }
}
