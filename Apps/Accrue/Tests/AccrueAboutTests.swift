import Foundation
import ShadowAppShell
import Testing

@testable import Accrue

@MainActor
@Suite("Shadow Accrue About", TestTimeLimit.quick)
struct AccrueAboutTests {
  @Test("should say what leaves the device, with Shadow Accrue's own lines between the shell's")
  func shouldSayWhatLeavesTheDeviceWithAccruesOwnLinesBetweenTheShells() {
    let lines = AboutDisclosure.accrue

    #expect(lines.map(\.id) == ["model-provider", "receipts", "exchange-rates", "sync", "keychain", "nothing-else"])
    for line in lines { #expect(line.text.isInCatalog, "\(line.id)") }
    #expect(String(localized: lines[1].text).hasPrefix("The text of a receipt goes to your AI provider only after you allow it"))
    #expect(String(localized: lines[2].text).contains("Only the currency codes and a date are sent"))
    #expect(String(localized: lines[3].text).contains("your vault is encrypted on this device"))
  }

  @Test("should find the About row's words in the Settings catalog")
  func shouldFindTheAboutRowsWordsInTheSettingsCatalog() {
    for key in ["About Shadow Accrue", "What leaves this device, and the notices of the third-party work Shadow Accrue includes."] {
      #expect(Bundle.main.localizedString(forKey: key, value: "MISSING", table: "Settings") != "MISSING", "\(key)")
    }
  }

  @Test("should show no privacy, support or contact row until Shadow Accrue has them")
  func shouldShowNoPrivacySupportOrContactRowUntilAccrueHasThem() {
    #expect(AboutLink.links(for: .accrue, version: AppVersion(version: "1.0", build: "1")).isEmpty)
  }
}

extension LocalizedStringResource {
  fileprivate var isInCatalog: Bool { bundle.resolved?.localizedString(forKey: key, value: "MISSING", table: table) ?? "MISSING" != "MISSING" }
}

extension LocalizedStringResource.BundleDescription {
  fileprivate var resolved: Bundle? {
    switch self {
    case .main: .main
    case .forClass(let type): Bundle(for: type)
    case .atURL(let url): Bundle(url: url)
    @unknown default: nil
    }
  }
}
