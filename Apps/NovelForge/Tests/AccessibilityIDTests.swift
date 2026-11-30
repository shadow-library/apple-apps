import Foundation
import ShadowTestSupport
import Testing

@testable import NovelForge

@Suite("NovelForgeAccessibilityID", TestTimeLimit.standard)
struct AccessibilityIDTests {
  private static let areas: [(area: String, fixed: [String])] = [
    ("settings", SettingsAccessibilityID.fixed),
    ("chat", ChatAccessibilityID.fixed),
    ("chapters", ChapterAccessibilityID.fixed),
    ("story-bible", StoryBibleAccessibilityID.fixed),
    ("notebook", NotebookAccessibilityID.fixed),
    ("story", StoryAccessibilityID.fixed),
    ("library", LibraryAccessibilityID.fixed),
    ("worker", WorkerAccessibilityID.fixed),
    ("navigation", NavigationAccessibilityID.fixed),
  ]

  private static func isWellFormed(_ id: String) -> Bool { id.wholeMatch(of: /novelforge(\.[a-z0-9]+(-[a-z0-9]+)*){3,}/) != nil }

  @Test("should declare unique identifiers across every area")
  func shouldDeclareUniqueIdentifiers() {
    let all = Self.areas.flatMap(\.fixed)
    #expect(Set(all).count == all.count)
  }

  @Test("should name every identifier novelforge.<area>.<screen>.<element> in kebab-case")
  func shouldFollowTheNamingForm() {
    for (area, fixed) in Self.areas {
      for id in fixed {
        #expect(Self.isWellFormed(id), "\(id)")
        #expect(id.hasPrefix("novelforge.\(area)."), "\(id)")
      }
    }
  }

  @Test("should not reuse the shared sheet confirm identifier")
  func shouldNotReuseTheSharedSheetConfirmIdentifier() {
    #expect(!Self.areas.flatMap(\.fixed).contains("shadow-sheet-confirm"))
  }
}
