import FolioCore
import Foundation
import Testing

@testable import Folio

@Suite("Folio accessibility ids", TestTimeLimit.quick)
struct FolioAccessibilityIDTests {
  private typealias Blocks = BlocksAccessibilityID
  private typealias Layouts = DatabaseLayoutsAccessibilityID
  private typealias Library = LibraryAccessibilityID
  private typealias Transfer = TransferAccessibilityID

  private static let areas: [(type: String, area: String, fixed: [String])] = [
    ("AppAccessibilityID", "app", AppAccessibilityID.fixed),
    ("BlocksAccessibilityID", "blocks", BlocksAccessibilityID.fixed),
    ("DatabaseAccessibilityID", "database", DatabaseAccessibilityID.fixed),
    ("DatabaseLayoutsAccessibilityID", "layouts", DatabaseLayoutsAccessibilityID.fixed),
    ("HistoryAccessibilityID", "history", HistoryAccessibilityID.fixed),
    ("ImportAccessibilityID", "import", ImportAccessibilityID.fixed),
    ("LibraryAccessibilityID", "library", LibraryAccessibilityID.fixed),
    ("OnboardingAccessibilityID", "onboarding", OnboardingAccessibilityID.fixed),
    ("PageAccessibilityID", "page", PageAccessibilityID.fixed),
    ("SearchAccessibilityID", "search", SearchAccessibilityID.fixed),
    ("SettingsAccessibilityID", "settings", SettingsAccessibilityID.fixed),
    ("SharedAccessibilityID", "shared", SharedAccessibilityID.fixed),
    ("TemplatesAccessibilityID", "templates", TemplatesAccessibilityID.fixed),
    ("TextBlockAccessibilityID", "text", TextBlockAccessibilityID.fixed),
    ("TransferAccessibilityID", "transfer", TransferAccessibilityID.fixed),
  ]

  /// The names of this app that end up in a row's id, as the screens pass them.
  private static let named: [String] = {
    var ids: [String] = []
    for command in SlashCommand.all.map(\.id) { ids += [Blocks.insert(command), Blocks.menu(command), TextBlockAccessibilityID.menuRow(command)] }
    ids.append(Blocks.insert("template"))
    for language in CodeLanguages.all { ids.append(Blocks.menu("language-\(language.id)")) }
    for color in FolioColor.allCases.map(\.rawValue) {
      ids += [Blocks.menu("color-\(color)"), Library.tagMenuColor(color), Library.chipColor(color), PageAccessibilityID.coverColor(color), SharedAccessibilityID.color(color)]
    }
    ids.append(SharedAccessibilityID.color("none"))
    for type in PropertyType.allCases { ids.append(DatabaseAccessibilityID.type(type.rawValue)) }
    for layout in ViewLayout.allCases { ids += [DatabaseAccessibilityID.addLayout(layout.rawValue), DatabaseAccessibilityID.layoutChoice(layout.rawValue)] }
    for kit in DatabaseKit.allCases { ids.append(DatabaseAccessibilityID.kit(kit.rawValue)) }
    for group in StatusGroup.allCases { ids.append(DatabaseAccessibilityID.optionNew(group.rawValue)) }
    for function in RollupFunction.allCases { ids.append(Layouts.tableCalculation(function.rawValue)) }
    ids.append(Layouts.tableCalculation("none"))
    for nudge in DateNudge.allCases { ids.append(Layouts.menuDate(nudge.rawValue)) }
    for scale in TimelineScale.allCases { ids.append(Layouts.timelineScale(scale.rawValue)) }
    for type in SearchType.allCases { ids.append(SearchAccessibilityID.kind(type.rawValue)) }
    for age in SearchChoices.Age.allCases { ids.append(SearchAccessibilityID.age(age.rawValue)) }
    for tip in SearchTip.allCases { ids.append(SearchAccessibilityID.tip(tip.rawValue)) }
    for sort in PageSort.allCases { ids.append(Library.tagSort(sort.rawValue)) }
    for place in [FolioPlace.home, .search, .templates, .conflicts, .trash] { ids.append(Library.sidebarPlace(place.text)) }
    for template in GalleryTemplate.allCases {
      ids += [TemplatesAccessibilityID.gallery(template), TemplatesAccessibilityID.galleryAdd(template), TemplatesAccessibilityID.pickerRow(.gallery(template), in: .gallery)]
    }
    return ids
  }()

  /// Every row of one page, block, tag or template, whose ids may differ in the list alone.
  private static let rows: [String] = {
    let (page, block, tag, template, option) = (PageID.new(), BlockID.new(), TagID.new(), TemplateID.new(), OptionID.new())
    let (version, conflict, field, day) = (VersionID.new(), ConflictID.new(), FieldKey.title, CivilDate(Date(timeIntervalSince1970: 0), in: .gmt))
    let parts = Blocks.Part.allCases.map { Blocks.part($0, block) }
    let blocks = [
      Blocks.text(.cell(block, column: "a")), Blocks.tableRow(block), Blocks.tableColumn(block, "a"), Blocks.columnBorder(block, "a"), Blocks.heading(block, block),
      Blocks.pageChoice(page), Blocks.reusable(template),
    ]
    let layouts = [
      Layouts.menuGroup(.none), Layouts.tableCell(page, field), Layouts.tableRowHandle(page), Layouts.tableRowMenu(page), Layouts.tableOpen(page), Layouts.tableColumn(field),
      Layouts.tableColumnMenu(field), Layouts.tableCalculate(field), Layouts.tableGroup(.none), Layouts.tableNewRow(nil), Layouts.tableNewRow(RowGroup.Key.none),
      Layouts.tableFilterOption(option), Layouts.boardColumnMenu(.none), Layouts.boardAdd(.none), Layouts.boardNewRow(.none), Layouts.boardStrip(.none), Layouts.boardShow(.none),
      Layouts.listRow(page), Layouts.listOpen(page), Layouts.listGroup(.none), Layouts.listNewRow(nil), Layouts.galleryGroup(.none), Layouts.galleryNewRow(nil),
      Layouts.calendarDay(day), Layouts.calendarMore(day), Layouts.calendarBar(page), Layouts.calendarListRow(page), Layouts.calendarPlace(page),
      Layouts.timelineGroup(.none), Layouts.timelineNewRow(nil), Layouts.timelineRow(page), Layouts.timelineBar(page), Layouts.timelineJump(page), Layouts.card(page),
    ]
    let library = [
      Library.outlinePage(page), Library.outlineExpand(page), Library.outlineAdd(page), Library.favorite(page), Library.recent(page), Library.homeCard(page),
      Library.homeToday(page), Library.homeFavorite(page), Library.homeEdited(page), Library.taggedPage(page), Library.trashRow(page), Library.trashRestore(page),
      Library.trashDelete(page), Library.pickerExpand(page), Library.pickerRow(.workspace), Library.pickerRow(.page(page)), Library.tag(tag), Library.chip(tag),
      Library.mergeTagRow(tag), Library.manageTagsRow(tag), Library.manageTagsMore(tag), Library.icon(.emoji("🌿")), Library.icon(.symbol("doc.text", nil)),
    ]
    let pages = [
      PageAccessibilityID.breadcrumb(page), PageAccessibilityID.subpage(page), PageAccessibilityID.folderPage(page), PageAccessibilityID.heading(block),
      PageAccessibilityID.mentionPage(page), PageAccessibilityID.mentionLink(block), PageAccessibilityID.mention(page, .block(block)),
    ]
    let others = [
      HistoryAccessibilityID.version(version), HistoryAccessibilityID.conflict(conflict), HistoryAccessibilityID.showOnPage(conflict), HistoryAccessibilityID.settleAll(page),
      HistoryAccessibilityID.settleAll(page, .keepBoth), HistoryAccessibilityID.settle(conflict, .keepCurrent), HistoryAccessibilityID.settle(conflict, .useKept),
      HistoryAccessibilityID.settle(conflict, .keepBoth), SearchAccessibilityID.scope(page), SearchAccessibilityID.tag(tag), SearchAccessibilityID.hit(page),
      SearchAccessibilityID.recent("Garden Redesign"), SearchAccessibilityID.forgetRecent("Garden Redesign"), TemplatesAccessibilityID.card(template),
      TemplatesAccessibilityID.repeating(template), TemplatesAccessibilityID.deletedRestore(template), TemplatesAccessibilityID.deletedRemove(template),
      TemplatesAccessibilityID.section(block), TemplatesAccessibilityID.use(page), TemplatesAccessibilityID.pickerRow(.own(template), in: .own),
      TemplatesAccessibilityID.pickerRow(.own(template), in: .recent), ImportAccessibilityID.outline(0), ImportAccessibilityID.finding(.backupAside),
      ImportAccessibilityID.finding(.pagesUnreadable), ImportAccessibilityID.finding(.attachmentAbsent), SettingsAccessibilityID.schedule(RowKey.make(template.uuid)),
    ]
    let backups = ["Willow House 2026-06-15.foliobackup"].flatMap { file in
      [
        Transfer.backup(file), Transfer.backupMenu(file), Transfer.backupRestore(file), Transfer.backupShare(file), Transfer.backupReveal(file), Transfer.backupDelete(file),
        Transfer.backupSwipeDelete(file),
      ]
    }
    return parts + blocks + layouts + library + pages + others + backups
  }()

  @Test("should cover every file that declares ids, so that a new area cannot go unchecked")
  func shouldCoverEveryArea() throws {
    let declared = try Self.sourceFiles().map(\.name).filter { $0.hasSuffix("AccessibilityID.swift") && $0 != "RowKeyAccessibilityID.swift" }
    #expect(Set(declared) == Set(Self.areas.map { "\($0.type).swift" }))
  }

  @Test("should keep every id apart from every other, in all areas together")
  func shouldKeepIdsApart() {
    let all = Self.areas.flatMap(\.fixed) + Self.rows
    let twice = Dictionary(grouping: all, by: \.self).filter { $0.value.count > 1 }.keys.sorted()
    #expect(twice.isEmpty, "\(twice)")
    #expect(Set(Self.named).count == Self.named.count && Set(Self.named).isDisjoint(with: all))
  }

  @Test("should name every fixed id folio.<area>.<screen>.<element>, in lowercase words joined by hyphens")
  func shouldNameFixedIds() {
    for (_, area, fixed) in Self.areas {
      for id in fixed {
        #expect(id.wholeMatch(of: /folio(\.[a-z0-9]+(-[a-z0-9]+)*){3,}/) != nil, "\(id)")
        #expect(id.hasPrefix("folio.\(area)."), "\(id)")
      }
    }
  }

  @Test("should name every row under its list in the same form, whatever its key is made of")
  func shouldNameRows() {
    let areas = Set(Self.areas.map(\.area))
    for id in Self.rows + Self.named {
      #expect(id.wholeMatch(of: /folio(\.[a-z0-9]+(-[a-z0-9]+)*){2,}\.row(\.[a-z0-9]+(-[a-z0-9]+)*)+/) != nil, "\(id)")
      #expect(areas.contains(String(id.split(separator: ".")[1])), "\(id)")
    }
  }

  @Test("should list every id that an area declares, so that the other tests see it")
  func shouldListEveryDeclaredId() throws {
    let files = try Self.sourceFiles()
    for (type, _, fixed) in Self.areas {
      let declaration = try #require(files.first { $0.name == "\(type).swift" }, "\(type).swift")
      let literals = Set(declaration.text.matches(of: /static let \w+ = "(folio\.[^"]+)"/).map { String($0.1) })
      #expect(!literals.isEmpty && literals.isSubset(of: fixed), "\(type) leaves out \(literals.subtracting(fixed).sorted())")
    }
  }

  @Test("should attach every id that an area declares to something on a screen")
  func shouldAttachEveryDeclaredId() throws {
    let files = try Self.sourceFiles()
    // The builders for the rows of tables are reached through the place of a text, inside the declaring file.
    let inner: Set = ["BlocksAccessibilityID.cell"]
    let screens = files.filter { !$0.name.contains("AccessibilityID") }.map(\.text).joined(separator: "\n")
    let attached = Set(screens.matches(of: /(\w+AccessibilityID)\.(\w+)/).map { "\($0.1).\($0.2)" }).union(inner)
    for file in files where file.name.contains("AccessibilityID") {
      let type = String(file.name.prefix { $0.isLetter })
      let names = Set(file.text.matches(of: /\n *static (?:let|func) (\w+)/).map { String($0.1) }).filter { $0 != "fixed" && !$0.hasSuffix("Keys") }
      for name in names where Self.areas.contains(where: { $0.type == type }) { #expect(attached.contains("\(type).\(name)"), "\(type).\(name) is on no screen") }
    }
  }

  @Test("should give the keys that flows choose by the same names the app has for them")
  @MainActor
  func shouldKeepTheKeysOfChoices() {
    #expect(Transfer.exportKindKeys.sorted() == ExportKind.allCases.map(\.rawValue).sorted())
    #expect(Transfer.restorePlacementKeys.sorted() == RestoreModel.Placement.allCases.map(\.key).sorted())
    #expect(AppAccessibilityID.tabKeys == FolioTab.allCases.map(\.rawValue))
  }

  @Test("should leave no id written out where it is attached")
  func shouldLeaveNoLiteralIds() throws {
    let literals = try Self.sourceFiles().filter { file in
      let shipped = file.text.firstRange(of: "#Preview").map { String(file.text[..<$0.lowerBound]) } ?? file.text
      let text = shipped.replacing(/\b(?:Locale|TimeZone|Calendar)\(identifier: *"[^"]*"/, with: "")
      return text.contains(/[iI]dentifier: *"|accessibilityIdentifier\( *"/)
    }
    #expect(literals.isEmpty, "\(literals.map(\.name))")
  }

  private static func sourceFiles() throws -> [(name: String, text: String)] {
    let sources = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../Sources").standardizedFileURL
    let enumerator = try #require(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
    var files: [(name: String, text: String)] = []
    for case let url as URL in enumerator where url.pathExtension == "swift" { files.append((url.lastPathComponent, try String(contentsOf: url, encoding: .utf8))) }
    return files
  }
}
