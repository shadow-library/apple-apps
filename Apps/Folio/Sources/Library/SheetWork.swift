import FolioCore
import Observation
import ShadowAppShell
import SwiftUI

/// What a sheet does, one thing at a time. A failure is said in the sheet, since the window under it can show nothing meanwhile.
@MainActor
@Observable
final class SheetWork {
  private(set) var isBusy = false
  var failure: PresentedError?
  @ObservationIgnored private var last: Task<Void, Never>?

  /// What a confirm button does: pressed again while it works, it does nothing.
  func run(_ work: @escaping @MainActor () async throws -> Void) {
    guard !isBusy else { return }
    isBusy = true
    Task {
      await perform(work)
      isBusy = false
    }
  }

  /// Small changes made one after the other, each kept in its turn.
  func add(_ work: @escaping @MainActor () async throws -> Void) {
    let before = last
    last = Task {
      await before?.value
      await perform(work)
    }
  }

  private func perform(_ work: @MainActor () async throws -> Void) async {
    do {
      try await work()
    } catch is CancellationError {
      return
    } catch {
      failure = FolioErrors.presented(error, headline: LibraryErrors.headline)
    }
  }
}

extension View {
  func failureAlert(_ work: SheetWork) -> some View { modifier(FailureAlert(work: work)) }
}

private struct FailureAlert: ViewModifier {
  let work: SheetWork

  func body(content: Content) -> some View {
    content.alert(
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
