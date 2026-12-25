import FolioCore
import Foundation
import Observation
import ShadowAppShell
import ShadowDesignSystem

/// What belongs to one window: where it is, and what it has to say.
@MainActor
@Observable
final class FolioWindowModel {
  let navigator = FolioNavigator()
  let toasts = ShadowToastCenter()
  /// Kept while the window shows other places, so that coming back finds the results again.
  let search = SearchModel()
  let steps = PageSteps()
  /// Formulas left with a mistake in them, to go on with when their editor opens again. A row's page and a panel each load the database anew, so neither can keep them.
  @ObservationIgnored var unfinishedFormulas: [PropertyID: String] = [:]
  /// Files dropped onto the window while a sheet was open.
  @ObservationIgnored private var dropped: [URL] = []
  /// Shown as an alert, since something the owner asked for did not happen.
  var failure: PresentedError?

  /// Shows the import of files that arrived. While another sheet is open they wait, and whoever closes it calls this again.
  func importFiles(_ files: [URL]) {
    dropped += files
    guard navigator.sheet == nil, !dropped.isEmpty else { return }
    navigator.sheet = .importFiles(dropped)
    dropped = []
  }

  /// Runs what a button or a menu asks for; a failure is said in this window, and neither a screen that has gone nor the end of the app cuts it off.
  func perform(_ headline: @escaping FolioErrors.Headline = { _ in nil }, _ work: @escaping @MainActor () async throws -> Void) {
    UnsavedWork.shared.hold(
      Task {
        do {
          try await work()
        } catch is CancellationError {
          return
        } catch {
          failure = FolioErrors.presented(error, headline: headline)
        }
      })
  }

  func say(_ message: LocalizedStringResource, systemImage: String? = nil, intent: ShadowIntent = .neutral, action: ShadowToastButton? = nil) {
    toasts.show(ShadowToast(message, systemImage: systemImage, intent: intent, action: action))
  }
}
