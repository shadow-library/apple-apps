#if os(macOS)
  import AppKit
  import SwiftUI
  import Testing

  @testable import ShadowAppShell

  @MainActor
  @Suite("Mac settings entry buttons", TestTimeLimit.quick)
  struct ShellEntryButtonTests {
    private static func width(_ view: some View) -> CGFloat {
      let hosting = NSHostingView(rootView: view.environment(SettingsTabs()))
      hosting.layoutSubtreeIfNeeded()
      return hosting.fittingSize.width
    }

    @Test("should build the Mac branch of every button that opens Settings")
    func shouldBuildEveryMacEntryButton() throws {
      let world = try SettingsFixtures.world()
      defer { world.tearDown() }

      #expect(Self.width(AISettingsButton(store: world.store) { _ in EmptyView() }) > 0)
      #expect(Self.width(SyncSettingsButton()) > 0)
      #expect(Self.width(SyncKeysButton(start: .overview)) > 0)
      #expect(Self.width(SyncKeysButton(start: .phraseSetup)) > 0)
    }
  }
#endif
