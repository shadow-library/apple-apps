import SwiftUI

/// Whether this device has been through onboarding, and what the owner chose there.
nonisolated enum OnboardingAnswer: String {
  case synced, local

  static let key = "com.shadow.apps.folio.onboarding.answer"
}

struct OnboardingView: View {
  let services: FolioServices
  let finish: (OnboardingAnswer) -> Void

  init(services: FolioServices, finish: @escaping (OnboardingAnswer) -> Void) {
    self.services = services
    self.finish = finish
  }

  var body: some View { EmptyView() }
}
