import Foundation
import NovelForgeCore
import Observation
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

/// Whether this device's first run is over: the welcome was answered here. Kept in this device's defaults, never synced.
struct LibraryWelcomeStore {
  static let key = "com.shadow.apps.novelforge.library.welcome-done"

  let defaults: UserDefaults

  func isDone() -> Bool {
    defaults.bool(forKey: Self.key)
  }

  func markDone() {
    defaults.set(true, forKey: Self.key)
  }
}

/// The welcome shows over the whole window on this device's first run, whatever the library holds, since a library synced from another device is
/// still new here; it ends when the owner starts a novel or goes on.
@MainActor
@Observable
final class LibraryWelcomeModel {
  private(set) var isDone: Bool
  /// The way into the demo, once the app offers one; without it the welcome offers none.
  var tryDemo: (() -> Void)?
  @ObservationIgnored private let store: LibraryWelcomeStore?

  /// A model with no store never shows the welcome and writes nothing: the demo's seeded library has no first run.
  init(store: LibraryWelcomeStore?) {
    self.store = store
    isDone = store.map { $0.isDone() } ?? true
  }

  static func live() -> LibraryWelcomeModel {
    let model = LibraryWelcomeModel(store: LibraryWelcomeStore(defaults: AppDefaults.suite(for: .novelForge)))
    #if DEBUG
      if NovelForgeUITestMode.answersWelcome { model.isDone = true }
    #endif
    return model
  }

  func dismiss() {
    guard !isDone else { return }
    store?.markDone()
    isDone = true
  }
}

struct LibraryWelcome: View {
  let welcome: LibraryWelcomeModel
  let library: LibraryModel
  @Environment(AIServices.self) private var services
  @State private var connecting = false
  @State private var hasProvider = true

  var body: some View {
    ShadowWelcome(
      mark: Image("AppMark"), title: Text("Welcome to Novel Forge", tableName: "Library"),
      features: [
        ShadowWelcomeFeature(
          id: "plan", systemImage: "list.bullet.rectangle", title: Text("Plan chapter by chapter", tableName: "Library"),
          message: Text("Start from a title and your notes, and shape the outline before the first page.", tableName: "Library")),
        ShadowWelcomeFeature(
          id: "write", systemImage: "pencil.line", title: Text("Write with a model you choose", tableName: "Library"),
          message: Text("Draft and revise with an AI model from a provider you connect.", tableName: "Library")),
        ShadowWelcomeFeature(
          id: "share", systemImage: "book", title: Text("Share a reading copy", tableName: "Library"),
          message: Text("Export a manuscript, or a reading copy to open in Shadow Reader.", tableName: "Library")),
      ],
      note: Text("Your library is stored on your devices and syncs only where you choose.", tableName: "Library"),
      identifier: LibraryAccessibilityID.welcomeTitle
    ) {
      Button {
        welcome.dismiss()
        library.present(.create)
      } label: {
        Text("Start Writing", tableName: "Library").frame(maxWidth: .infinity)
      }
      .buttonStyle(.shadowFilled)
      .accessibilityIdentifier(LibraryAccessibilityID.welcomeStart)
      if !hasProvider {
        Button {
          connecting = true
        } label: {
          Text("Connect a Provider", tableName: "Library").frame(maxWidth: .infinity)
        }
        .buttonStyle(.shadowBordered)
        .accessibilityHint(Text("Anthropic recommended", tableName: "Library"))
        .accessibilityIdentifier(LibraryAccessibilityID.welcomeConnect)
      }
      if let tryDemo = welcome.tryDemo {
        Button(action: tryDemo) {
          Text("Try the Demo", tableName: "Library").frame(maxWidth: .infinity)
        }
        .buttonStyle(.shadowBordered)
        .accessibilityIdentifier(LibraryAccessibilityID.welcomeTryDemo)
      }
      Button {
        welcome.dismiss()
      } label: {
        Text("Continue", tableName: "Library")
      }
      .buttonStyle(.borderless)
      .accessibilityIdentifier(LibraryAccessibilityID.welcomeContinue)
    }
    .aiProviderSheet(isPresented: $connecting, services: services) {}
    .task(id: ProviderCheck(keysRevision: services.keysRevision, settings: services.settings)) { hasProvider = services.isReadyForStandardCalls }
  }
}

private struct ProviderCheck: Equatable {
  let keysRevision: Int
  let settings: AISettings
}
