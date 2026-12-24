import FolioCore
import Foundation
import Testing

@testable import Folio

@Suite("Templates to choose from", TestTimeLimit.quick)
struct TemplateCatalogTests {
  private static func entry(_ name: String, _ variant: TemplateVariant = .page, summary: String = "") -> TemplateEntry {
    TemplateEntry(choice: .own(TemplateID(UUID())), name: name, summary: summary, variant: variant)
  }

  private static func id(_ entry: TemplateEntry) -> TemplateID? { if case .own(let id) = entry.choice { id } else { nil } }

  @Test func shouldOfferOnlyWhatFitsThePlace() {
    let own = [Self.entry("Plan"), Self.entry("Tasks", .database), Self.entry("Signature", .block)]
    let page = TemplateCatalog.sections(for: .newPage(.workspace), own: own, gallery: [])
    #expect(page.flatMap(\.entries).map(\.name) == ["Plan", "Tasks"])
    let blocks = TemplateCatalog.sections(for: .blocks(PageID(UUID()), after: nil), own: own, gallery: [])
    #expect(blocks.map(\.kind) == [.blocks, .own])
    #expect(blocks.flatMap(\.entries).map(\.name) == ["Signature", "Plan"])
    for target in [TemplateTarget.newPage(.database(PageID(UUID()))), .newRow(PageID(UUID()), NewRowPlace())] {
      let row = TemplateCatalog.sections(for: target, own: own, rows: [Self.entry("Bug")], gallery: [])
      #expect(row.map(\.kind) == [.rows, .own])
      #expect(row.flatMap(\.entries).map(\.name) == ["Bug", "Plan"])
    }
  }

  @Test func shouldKeepTheJournalOutOfPages() {
    let blocks = TemplateCatalog.sections(for: .blocks(PageID(UUID()), after: nil), own: [])
    #expect(!blocks.flatMap(\.entries).contains { $0.choice == .gallery(.dailyJournal) })
    #expect(TemplateCatalog.sections(for: .newPage(.workspace), own: []).flatMap(\.entries).contains { $0.choice == .gallery(.dailyJournal) })
  }

  @Test func shouldListRecentTemplatesOnlyWhenThereAreMany() {
    let few = (0..<3).map { Self.entry("Plan \($0)") }
    let many = (0..<8).map { Self.entry("Plan \($0)") }
    #expect(TemplateCatalog.sections(for: .newPage(.workspace), own: few, gallery: [], recent: few.compactMap(Self.id)).map(\.kind) == [.own])
    let recent = [many[5], many[2]].compactMap(Self.id)
    let sections = TemplateCatalog.sections(for: .newPage(.workspace), own: many, gallery: [], recent: recent)
    #expect(sections.map(\.kind) == [.recent, .own])
    #expect(sections[0].entries.map(\.name) == ["Plan 5", "Plan 2"])
    #expect(TemplateCatalog.sections(for: .newPage(.workspace), own: many, gallery: [], recent: recent, search: "plan 2").map(\.kind) == [.own])
  }

  @Test func shouldFindEveryWordInTheNameOrTheSummary() {
    let own = [Self.entry("Weekly Review", summary: "Look back and plan"), Self.entry("Recipe")]
    let found = TemplateCatalog.sections(for: .newPage(.workspace), own: own, gallery: [], search: "review PLAN")
    #expect(found.flatMap(\.entries).map(\.name) == ["Weekly Review"])
    #expect(TemplateCatalog.sections(for: .newPage(.workspace), own: own, gallery: [], search: "nothing").isEmpty)
  }

  @Test func shouldRememberTheLastFewOnce() {
    let ids = (0..<6).map { _ in TemplateID(UUID()) }
    let recent = ids.reduce([]) { RecentTemplates.adding($1, to: $0) }
    #expect(recent == Array(ids.reversed().prefix(RecentTemplates.limit)))
    #expect(RecentTemplates.adding(recent[2], to: recent).count == RecentTemplates.limit)
    #expect(RecentTemplates.adding(recent[2], to: recent).first == recent[2])
  }

  @Test("should draw and render every built-in template", arguments: GalleryTemplate.allCases)
  func shouldDrawEachBuiltInTemplate(template: GalleryTemplate) throws {
    let context = TemplateBench.context()
    let content = TemplateGallery.content(of: template, on: context.day)
    let sketch = try #require(TemplateSketch(content))
    #expect(sketch.isDatabase == (template.variant == .database))
    #expect(sketch.isDatabase ? !sketch.columns.isEmpty : !sketch.lines.isEmpty)
    #expect(sketch.lines.count <= TemplateSketch.lineLimit + 1)
    let answers = SampleAnswers.make(for: content.template.form, named: template.name, in: context)
    let page = try #require(RenderedTemplate(content, answers: answers, in: context))
    #expect((page.table != nil) == (template.variant == .database))
    let types = page.blocks.ordered.compactMap { page.blocks[$0]?.type.known }
    #expect(!types.contains(.databaseView), "a database that is not in the workspace shows as a table")
    #expect(!types.contains(.conditional))
    #expect(page == RenderedTemplate(content, answers: answers, in: context), "made again, it is the same")
  }

  @Test func shouldExplainEachVariableWithWhatItGives() {
    let context = TemplateBench.context(parent: "Projects")
    let form = [FormField(key: "guest", label: "Who is it with?")]
    let variables = VariableReference.groups(for: form, in: context).flatMap(\.variables)
    #expect(Set(variables.map(\.text)).count == variables.count)
    let examples = Dictionary(uniqueKeysWithValues: variables.map { ($0.text, $0.example) })
    #expect(examples["{{guest}}"] == "Guest" && examples["{{weekday}}"] == "Monday" && examples["{{parent}}"] == "Projects" && examples["{{year}}"] == "2026")
    #expect(examples.values.allSatisfy { !$0.contains("{{") })
  }
}
