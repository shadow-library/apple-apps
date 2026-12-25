import Foundation
import ShadowAppShell
import ShadowCore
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
    ("export", ExportAccessibilityID.fixed),
    ("images", ImagesAccessibilityID.fixed),
    ("pending", PendingAccessibilityID.fixed),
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

  @Test("should name every row identifier <base>.row.<key> in kebab-case for the keys the app uses")
  func shouldNameRowIdentifiers() {
    let novel = UUID()
    let rows =
      [
        LibraryAccessibilityID.novelRow(novel), LibraryAccessibilityID.checklistActions("first_volume_goal"), ChapterAccessibilityID.chapterRow(12),
        ChapterAccessibilityID.volumeRow("Volume_1|a"), ChapterAccessibilityID.volumeRow(""), PendingAccessibilityID.open("job:generate:Novel/Chapter:2"),
        PendingAccessibilityID.reviewUpdates(chapter: 3), PendingAccessibilityID.retryActions(novel),
        ChapterAccessibilityID.editorFormat("system-panel"), ChapterAccessibilityID.editorInsert("system-panel"), ImagesAccessibilityID.placeRow("0a-1b"),
        StoryBibleAccessibilityID.entryRow("entity:harbor_tower"),
      ]
      + NovelSection.allCases.map { NavigationAccessibilityID.sectionRow($0.accessibilityKey) }
    #expect(Set(rows).count == rows.count)
    for row in rows { #expect(Self.isWellFormed(row) && row.contains(".row."), "\(row)") }
    #expect(LibraryAccessibilityID.novelRow(novel) == "novelforge.library.sidebar.novel.row.\(novel.uuidString.lowercased())")
    #expect(NavigationAccessibilityID.sectionRow(NovelSection.storyBible.accessibilityKey) == "novelforge.navigation.sidebar.section.row.story-bible")
    #expect(ChapterAccessibilityID.volumeRow("Volume_1|a") == "novelforge.chapters.reader.volume.row.volume-1-a")
  }

  @Test("should declare a novel action identifier for every action in both placements")
  func shouldDeclareNovelActionIdentifiers() {
    for action in LibraryAccessibilityID.NovelAction.allCases {
      for placement in [LibraryAccessibilityID.ActionPlacement.toolbar, .contextMenu] {
        #expect(LibraryAccessibilityID.fixed.contains(LibraryAccessibilityID.action(action, in: placement)))
      }
    }
  }

  @Test("should keep the identifiers that replaced the ad hoc literals under the chapters area")
  func shouldReplaceTheAdHocLiterals() {
    #expect(ChapterAccessibilityID.fixed.contains(ChapterAccessibilityID.generate))
    #expect(ChapterAccessibilityID.fixed.contains(ChapterAccessibilityID.approve))
    #expect(ChapterAccessibilityID.fixed.contains(ChapterAccessibilityID.approved))
  }

  @Test("should not leave a string-literal accessibility identifier in the sources")
  func shouldNotLeaveALiteralIdentifier() throws {
    let sources = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../Sources").standardizedFileURL
    let files = try #require(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
    var literals: [String] = []
    for case let url as URL in files where url.pathExtension == "swift" {
      let source = try String(contentsOf: url, encoding: .utf8).replacing(#/\b(?:Locale|TimeZone|Calendar)\(identifier:\s*"[^"]*"/#, with: "")
      if source.contains(#/[iI]dentifier:\s*"|accessibilityIdentifier\(\s*"/#) { literals.append(url.lastPathComponent) }
    }
    #expect(literals.isEmpty, "\(literals)")
  }

  @Test("should keep every allowed-sharing row identifier distinct")
  func shouldKeepConsentRowIdentifiersDistinct() {
    let consents = ["api.anthropic.com", "openrouter.ai"].flatMap { host in ConsentDisclosure.novelForge.map { "\(host)|\($0.dataClass)" } }
    #expect(Set(consents.map(ShellAccessibilityID.aiConsentRevoke.row)).count == consents.count)
  }

  @Test("should not reuse the shared sheet confirm identifier")
  func shouldNotReuseTheSharedSheetConfirmIdentifier() {
    #expect(!Self.areas.flatMap(\.fixed).contains("shadow-sheet-confirm"))
  }
}
