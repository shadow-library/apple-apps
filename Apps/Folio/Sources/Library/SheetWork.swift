import FolioCore
import Observation
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

/// What a sheet does, one thing at a time. A failure is said in the sheet, since the window under it can show nothing meanwhile.
@MainActor
@Observable
final class SheetWork {
  private(set) var isBusy = false
  var failure: PresentedError?
  @ObservationIgnored private var last: Task<Void, Never>?

  func run(_ work: @escaping @MainActor () async throws -> Void) {
    guard !isBusy else { return }
    isBusy = true
    hold(
      Task {
        await perform(work)
        isBusy = false
      })
  }

  /// What closes the sheet. Return pressed again while it closes must not do the same thing twice, so a sheet that did what it was for stays busy.
  func finish(_ work: @escaping @MainActor () async throws -> Void) {
    guard !isBusy else { return }
    isBusy = true
    hold(Task { if await !perform(work) { isBusy = false } })
  }

  /// Small changes made one after the other, each kept in its turn.
  func add(_ work: @escaping @MainActor () async throws -> Void) {
    let before = last
    let task = Task {
      await before?.value
      await perform(work)
    }
    last = task
    hold(task)
  }

  /// The app waits for it when it quits.
  private func hold(_ task: Task<Void, Never>) { UnsavedWork.shared.hold(task) }

  @discardableResult
  private func perform(_ work: @MainActor () async throws -> Void) async -> Bool {
    do {
      try await work()
      return true
    } catch is CancellationError {
      return false
    } catch {
      failure = FolioErrors.presented(error, headline: LibraryErrors.headline)
      return false
    }
  }
}

extension View {
  func failureAlert(_ work: SheetWork) -> some View { modifier(FailureAlert(work: work)) }
}

private struct FailureAlert: ViewModifier {
  let work: SheetWork

  func body(content: Content) -> some View {
    content.shadowAlert(
      Text(verbatim: work.failure?.headline ?? ""), isPresented: Binding(get: { work.failure != nil }, set: { if !$0 { work.failure = nil } }), presenting: work.failure
    ) { _ in
      Button(role: .cancel) {
      } label: {
        Text("OK", tableName: "Workspace")
      }
      .accessibilityIdentifier(LibraryAccessibilityID.failureOK)
    } message: { failure in
      if let detail = failure.detail { Text(verbatim: detail) }
    }
  }
}
