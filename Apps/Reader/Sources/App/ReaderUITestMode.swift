#if DEBUG
  import ShadowAppShell
  import ShadowCore

  nonisolated enum ReaderUITestScenario: String {
    case empty
  }

  nonisolated enum ReaderUITestMode {
    static let scenario: ReaderUITestScenario? = resolveScenario(UITestMode.current?.options)

    static func validateScenario() {
      _ = scenario
    }

    private static func resolveScenario(_ options: UITestLaunchOptions?) -> ReaderUITestScenario? {
      guard let name = options?.scenario else { return nil }
      guard let scenario = ReaderUITestScenario(rawValue: name) else {
        fatalError("UI-test launch refused (\(UITestLaunchOptions.flag)Scenario): \(name) is not a Reader scenario")
      }
      return scenario
    }
  }
#endif
