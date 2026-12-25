import Accessibility
import FolioCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

/// The first start. Every window shows the same page of it, and all of them become the workspace once it is over.
struct OnboardingView: View {
  let services: FolioServices
  let finish: (OnboardingAnswer) -> Void
  @State private var window = FolioWindowModel()
  /// Where the window that follows opens.
  @SceneStorage(FolioPlace.storageKey) private var place: String?

  init(services: FolioServices, finish: @escaping (OnboardingAnswer) -> Void) {
    self.services = services
    self.finish = finish
  }

  private var model: OnboardingModel { services.onboarding }

  var body: some View {
    Group {
      switch model.stage {
      case .welcome: OnboardingWelcome { model.start() }
      case .storage: OnboardingStorage(model: model, sync: services.sync)
      case .arriving: OnboardingArrival(model: model, sync: services.sync, pages: services.library.tree?.count ?? 0)
      case .beginning: OnboardingBeginning(model: model, services: services, window: window)
      case .phrase: OnboardingPhrase(model: model, sync: services.sync)
      }
    }
    // The pages come and go by themselves too, as when the storage has been read, and VoiceOver would stay where nothing is any more.
    .onChange(of: model.stage) { AccessibilityNotification.ScreenChanged().post() }
    .onChange(of: model.arrival) { AccessibilityNotification.ScreenChanged().post() }
    .hostsWindow(window, services: services) { place in if let page = place.page { model.land(on: page) } }
    // What a window kept from an earlier workspace names pages that are not in this one. The first window to finish takes the others along, so it goes at once.
    .onAppear { place = nil }
    .onChange(of: model.outcome, initial: true) { _, outcome in
      guard let outcome else { return }
      place = outcome.landing.map { FolioPlace.page($0).text }
      finish(outcome.answer)
    }
  }
}
