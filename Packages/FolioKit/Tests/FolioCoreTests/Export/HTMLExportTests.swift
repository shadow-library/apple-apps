import Foundation
import ShadowCore
import Testing

@testable import FolioCore

@Suite("HTML export", TestTimeLimit.standard)
struct HTMLExportTests {
  /// Addresses in the pages of a site that lead to no file or no place in one.
  static func brokenLinks(in files: ExportedFiles) throws -> [String] {
    let pages = files.entries.filter { $0.key.hasSuffix(".html") }.mapValues { String(decoding: $0, as: UTF8.self) }
    let ids = pages.mapValues { text in Set(text.matches(of: /\sid="([^"]*)"/).map { String($0.1) }) }
    var broken = [String]()
    for (path, text) in pages {
      for match in text.matches(of: /\s(?:href|src)="([^"]*)"/) {
        let address = String(match.1).replacing("&amp;", with: "&")
        if MarkupAddress.scheme(of: address) != nil || address == "notes/page.txt" { continue }
        guard let (target, fragment) = ExportReading.resolve(address, from: path), files.entries[target] != nil, fragment.map({ ids[target]?.contains($0) ?? false }) ?? true else {
          broken.append("\(address) in \(path)")
          continue
        }
      }
    }
    return broken
  }

  @Test func shouldMakeASiteThatLeadsEverywhere() async throws {
    let rich = try await RichWorkspace.make()
    let files = try await rich.desk.export(.workspace, as: .html)
    #expect(
      files.paths == [
        "Archive.html", "Archive/Old Notes.html", "Attachments/File.png", "Attachments/Report.pdf", "Attachments/Sea & Sky.png", "Home.html", "Home/Guide- Start - Here.html",
        "Home/Tasks.html", "Home/Tasks/Write, quoted.html", "People.html", "index.html", "style.css",
      ])
    expectNone(try Self.brokenLinks(in: files))
    let index = try files.text("index.html")
    for path in ["Home.html", "Home/Guide-%20Start%20-%20Here.html", "Home/Tasks.html", "Archive/Old%20Notes.html", "People.html"] { #expect(index.contains("href=\"\(path)\"")) }
    #expect(files.result.warnings.map(\.code) == [.databaseViews, .savedViews])
    let row = try files.text("Home/Tasks/Write, quoted.html")
    #expect(
      row.contains(
        "<nav class=\"breadcrumb\" aria-label=\"Pages\"><a href=\"../../index.html\">Workspace</a> / <a href=\"../../Home.html\">Home</a> / <a href=\"../Tasks.html\">Tasks</a></nav>"
      ))
    #expect(row.contains("<th scope=\"row\">Priority</th><td><span class=\"selected-value folio-back-orange\">High</span></td>"))
    let table = try files.text("Home/Tasks.html")
    #expect(table.contains("<td><a href=\"Tasks/Write%2C%20quoted.html\">Write, \"quoted\"</a></td><td>Two <strong>bold</strong><br>lines</td><td>2.5</td>"))
    #expect(table.contains("<a href=\"../Attachments/Report.pdf\">Report.pdf</a>"))
    #expect(try files.text("Home.html").contains("<html lang=\"en\">"))
  }

  @Test func shouldListWhatAPageDoesNotLeadTo() async throws {
    let desk = try TestDesk()
    let page = try await desk.addPage("Page")
    let named = try await desk.addPage("Named", in: .page(page))
    try await desk.addPage("Unnamed <b>", in: .page(page))
    try await desk.write([BlockBranch(.text(.paragraph, "x", InlineStyle(target: .page(named))))], on: page)
    let text = try await desk.export(.pages([page], withSubpages: true), as: .html).text("Page.html")
    #expect(text.contains("<hr>\n<p><strong>Pages</strong></p>\n<ul>\n<li><a href=\"Page/Unnamed%20b.html\">Unnamed &lt;b&gt;</a></li>\n</ul>"))
    let rich = try await RichWorkspace.make()
    let home = try await rich.desk.export(.workspace, as: .html).text("Home.html")
    #expect(!home.contains("<strong>Pages</strong>"), "it shows its database and links to the guide")
  }

  @Test func shouldWriteOnePageAsOneFileThatNeedsNoOther() async throws {
    let desk = try TestDesk()
    let page = try await desk.addPage("Alone", [BlockBranch(.text(.paragraph, "Words"))])
    let files = try await desk.export(.pages([page], withSubpages: true), as: .html)
    #expect(files.paths == ["Alone.html"])
    let text = try files.text("Alone.html")
    #expect(text.contains("<style>") && !text.contains("<link") && !text.contains("breadcrumb"))
    let database = try await desk.newDatabase()
    try await desk.databases.addRow(to: database, title: "Row")
    #expect(try await desk.export(.database(database), as: .html).paths == ["Tasks.html", "index.html", "style.css"])
  }

  @Test func shouldLetNoTitleOutOfItsPlace() async throws {
    let desk = try TestDesk()
    let title = "</title><script>alert(1)</script>\"'&"
    let outer = try await desk.addPage(title)
    try await desk.addPage(title, [BlockBranch(.text(.paragraph, title, InlineStyle(target: .page(outer))))], in: .page(outer))
    let files = try await desk.export(.workspace, as: .html)
    #expect(files.paths.filter { $0.hasSuffix(".html") }.count == 3)
    for path in files.paths where path.hasSuffix(".html") { #expect(try !files.text(path).contains("<script")) }
    expectNone(try Self.brokenLinks(in: files))
  }

  @Test func shouldCallNoPageAsTheSiteItself() async throws {
    let desk = try TestDesk()
    for title in ["index", "Index", "style.css", "Attachments"] { try await desk.addPage(title) }
    let files = try await desk.export(.workspace, as: .html)
    #expect(files.paths == ["Attachments 2.html", "Index 3.html", "index 2.html", "index.html", "style-css.html", "style.css"])
    expectNone(try Self.brokenLinks(in: files))
  }
}
