import ProjectDescription

let name: Template.Attribute = .required("name")
let platform: Template.Attribute = .optional("platform", default: "ios")

let template = Template(
  description: "A new app under Apps/ wired to the shared ShadowKit modules",
  attributes: [name, platform],
  items: [
    .string(
      path: "Apps/\(name)/Project.swift",
      contents: """
        import ProjectDescription
        import ProjectDescriptionHelpers

        let project = Project.app(
          name: "\(name)",
          platform: .\(platform),
          dependencies: [.shared(.core), .shared(.designSystem), .shared(.appShell)],
          includesUITests: true
        )

        """
    ),
    .string(
      path: "Apps/\(name)/Sources/\(name)App.swift",
      contents: """
        import ShadowAppShell
        import SwiftUI

        @main
        struct \(name)App: App {
          init() {
            #if DEBUG
              UITestMode.validateLaunch()
              \(name)UITestMode.validateScenario()
            #endif
          }

          var body: some Scene {
            WindowGroup {
              ContentView()
            }
          }
        }

        """
    ),
    .string(
      path: "Apps/\(name)/Sources/ContentView.swift",
      contents: """
        import ShadowDesignSystem
        import SwiftUI

        struct ContentView: View {
          var body: some View {
            Text("\(name)")
              .font(.largeTitle)
              .padding(Spacing.space4)
              .accessibilityIdentifier(ContentAccessibilityID.title)
          }
        }

        #Preview {
          ContentView()
        }

        """
    ),
    .string(
      path: "Apps/\(name)/Tests/\(name)Tests.swift",
      contents: """
        import Testing

        @testable import \(name)

        @Suite("\(name)")
        struct \(name)Tests {
          @Test("should launch")
          func launches() {
            #expect(Bool(true))
          }
        }

        """
    ),
    .string(
      path: "Apps/\(name)/Sources/ContentAccessibilityID.swift",
      contents: """
        import Foundation

        nonisolated enum ContentAccessibilityID {
          static let title = "{{ name | lowercase }}.content.title"

          static let fixed: [String] = [
            title
          ]
        }

        """
    ),
    .string(
      path: "Apps/\(name)/Sources/UITest/\(name)UITestMode.swift",
      contents: """
        #if DEBUG
          import ShadowAppShell
          import ShadowCore

          nonisolated enum \(name)UITestScenario: String {
            case empty
          }

          nonisolated enum \(name)UITestMode {
            static let scenario: \(name)UITestScenario? = resolveScenario(UITestMode.current?.options)

            static func validateScenario() {
              _ = scenario
            }

            private static func resolveScenario(_ options: UITestLaunchOptions?) -> \(name)UITestScenario? {
              guard let name = options?.scenario else { return nil }
              guard let scenario = \(name)UITestScenario(rawValue: name) else {
                fatalError("UI-test launch refused (\\(UITestLaunchOptions.flag)Scenario): \\(name) is not a \(name) scenario")
              }
              return scenario
            }
          }
        #endif

        """
    ),
    .string(
      path: "Apps/\(name)/UITests/\(name)SmokeFlows.swift",
      contents: """
        import ShadowUITesting
        import XCTest

        nonisolated final class \(name)SmokeFlows: XCTestCase {
          private static var launch: Flow {
            Flow(
              id: "{{ name | lowercase }}.smoke.launch", title: "\(name) launches", app: "\(name)", tags: ["smoke"],
              steps: [
                Step("Launch", expected: "\(name) opens on its first screen.", audit: .skip) { context in
                  try context.waitFor(ContentAccessibilityID.title)
                }
              ])
          }

          @MainActor
          func testShouldLaunch() throws {
            try Self.launch.run(in: self)
          }
        }

        """
    ),
    .string(
      path: "Apps/\(name)/\(name)UITests.xctestplan",
      contents: """
        {
          "configurations" : [
            {
              "id" : "6D1F3C52-8B0E-4A57-9C21-3E7A5B94D0F8",
              "name" : "Default",
              "options" : {

              }
            }
          ],
          "defaultOptions" : {
            "language" : "en",
            "preferredScreenCaptureFormat" : "screenRecording",
            "region" : "US",
            "systemAttachmentLifetime" : "keepAlways",
            "uiTestingScreenshotsLifetime" : "keepAlways",
            "userAttachmentLifetime" : "keepAlways"
          },
          "testTargets" : [
            {
              "target" : {
                "containerPath" : "container:\(name).xcodeproj",
                "identifier" : "000000000000000000000000",
                "name" : "\(name)UITests"
              }
            }
          ],
          "version" : 1
        }

        """
    ),
    .string(path: "Apps/\(name)/Resources/Assets.xcassets/Contents.json", contents: #"{ "info" : { "author" : "xcode", "version" : 1 } }"# + "\n"),
    .string(
      path: "Apps/\(name)/Resources/Assets.xcassets/AppIcon.appiconset/Contents.json",
      contents: #"{ "images" : [ { "idiom" : "universal", "platform" : "ios", "size" : "1024x1024" } ], "info" : { "author" : "xcode", "version" : 1 } }"# + "\n"
    ),
    .string(
      path: "Apps/\(name)/Resources/Assets.xcassets/AccentColor.colorset/Contents.json",
      contents: #"{ "colors" : [ { "idiom" : "universal" } ], "info" : { "author" : "xcode", "version" : 1 } }"# + "\n"
    ),
  ]
)
