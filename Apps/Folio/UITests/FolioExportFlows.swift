import ShadowUITesting
import XCTest

nonisolated final class FolioExportFlows: XCTestCase {
  @MainActor
  func testShouldExportAPageInEveryFormat() throws {
    try Flow(
      id: "folio.export.page", title: "A page and the pages inside it become a file in every format", app: FolioFlows.app, tags: ["transfer"], launch: FolioFlows.workspace,
      coverageExemptions: .folio,
      steps: FolioExports.steps(.page) + [
        Step("Leave out the pages inside it", expected: "The page alone is one Markdown file, which the system can show.") { context in
          try context.closeExport()
          try context.choosePageOption(LibraryAccessibilityID.menuExport, titled: "Export…")
          try context.chooseFormat("markdown", among: FolioExports.Subject.page.kinds)
          try context.reveal(TransferAccessibilityID.exportSubpages)
          try context.toggle(TransferAccessibilityID.exportSubpages)
          try context.requireSwitch(TransferAccessibilityID.exportSubpages, isOn: false, because: "it was just turned off")
          try context.makeFile("markdown", named: "Garden Redesign.md")
        } assertions: { context in
          try context.requireFinishedFile(canBeShown: true)
        },
        FolioExports.close { context in
          try context.requireValue(PageAccessibilityID.title, "Garden Redesign", because: "an export changes nothing")
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldExportADatabaseInEveryFormat() throws {
    try Flow(
      id: "folio.export.database", title: "A database becomes a file in every format, a table for spreadsheets too", app: FolioFlows.app, tags: ["transfer"],
      launch: FolioFlows.workspace, coverageExemptions: .folio,
      steps: FolioExports.steps(.database) + [
        FolioExports.close { context in
          try context.requirePresent(FolioRow.cell("order-plants"), because: "the table is on screen as it was")
        }
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldExportTheWorkspaceInEveryFormat() throws {
    try Flow(
      id: "folio.export.workspace", title: "The whole workspace becomes a file in every format, from the settings", app: FolioFlows.app, tags: ["transfer"],
      launch: FolioFlows.workspace, coverageExemptions: .folio + .settingsTabs,
      steps: FolioExports.steps(.workspace) + [
        FolioExports.close { context in
          try context.requirePresent(SettingsAccessibilityID.dataExport, because: "the settings are on screen as they were")
        }
      ]
    ).run(in: self)
  }

  /// The system's print panel stays closed under a UI test, and the app says how often it asked for it instead: nothing takes a flow out of that panel on every device.
  @MainActor
  func testShouldPrintAPage() throws {
    try Flow(
      id: "folio.export.print", title: "A finished PDF goes to the system's print panel", app: FolioFlows.app, tags: ["transfer"], launch: FolioFlows.workspace,
      devices: [.phone, .pad, .mac], coverageExemptions: .folio,
      steps: [
        Step("Make a PDF of a page", expected: "It can be printed.") { context in
          try context.waitForLaunch()
          try context.openPage(Seeded.page("trip-plan"), titled: "Trip Plan")
          try context.choosePageOption(LibraryAccessibilityID.menuExport, titled: "Export…")
          try context.chooseFormat("pdf", among: FolioExports.Subject.page.kinds)
          try context.makeFile("pdf", named: "Trip Plan.pdf")
        } assertions: { context in
          try context.requirePresent(TransferAccessibilityID.exportPrint, because: "a PDF can be printed from here")
          try context.requireAbsent(TransferAccessibilityID.exportPrintPanel, because: "nobody asked to print yet")
        },
        Step("Print it", expected: "Everything is ready for the print panel, which is asked for once.") { context in
          try context.press(TransferAccessibilityID.exportPrint)
        } assertions: { context in
          try context.requireValue(TransferAccessibilityID.exportPrintPanel, "1", because: "the panel would have opened")
          try context.requireAbsent(TransferAccessibilityID.exportPrintFailed, because: "the system takes the file")
        },
        Step("Print it once more", expected: "The file is still there and goes to the panel again.") { context in
          try context.press(TransferAccessibilityID.exportPrint)
        } assertions: { context in
          try context.requireValue(TransferAccessibilityID.exportPrintPanel, "2", because: "a file can be printed as often as the owner likes")
          try context.requireAbsent(TransferAccessibilityID.exportPrintFailed, because: "the system takes the file again")
        },
        FolioExports.close { context in
          try context.requireValue(PageAccessibilityID.title, "Trip Plan", because: "printing changes nothing")
        },
      ]
    ).run(in: self)
  }
}

/// Each thing that can be exported, a step for every format. `SeededTransferTests` holds the same formats and names against the app's own model.
enum FolioExports {
  struct File {
    let kind: String
    let name: String
    /// Whether the system can show it, which it cannot do with several files in one or with a file of the app's own.
    var canBeShown = false
  }

  enum Subject {
    case page, database, workspace

    /// In the order the picker lists them (`ExportModel.kinds`), which is also the one they are made in here.
    var files: [File] {
      switch self {
      case .page:
        [
          File(kind: "pdf", name: "Garden Redesign.pdf", canBeShown: true), File(kind: "markdown", name: "Garden Redesign.zip"),
          File(kind: "html", name: "Garden Redesign.zip"), File(kind: "pages", name: "Garden Redesign.foliopages"),
        ]
      case .database:
        [
          File(kind: "pdf", name: "Tasks.pdf", canBeShown: true), File(kind: "markdown", name: "Tasks.zip"), File(kind: "html", name: "Tasks.zip"),
          File(kind: "csv", name: "Tasks.csv", canBeShown: true), File(kind: "pages", name: "Tasks.foliopages"),
        ]
      case .workspace:
        [
          File(kind: "backup", name: "Willow House 2026-06-15.foliobackup"), File(kind: "pdf", name: "Willow House.pdf", canBeShown: true),
          File(kind: "markdown", name: "Willow House.zip"), File(kind: "html", name: "Willow House.zip"), File(kind: "csv", name: "Willow House.zip"),
        ]
      }
    }

    var kinds: [String] { files.map(\.kind) }

    @MainActor
    fileprivate func open(_ context: FlowContext) throws {
      switch self {
      case .page: try context.openPage(Seeded.page("garden-redesign"), inside: [Seeded.page("projects")], titled: "Garden Redesign")
      case .database: try context.openTasks()
      case .workspace: try context.openSettingsPage("data")
      }
    }

    @MainActor
    fileprivate func openExport(_ context: FlowContext) throws {
      if self == .workspace { try context.press(SettingsAccessibilityID.dataExport) } else { try context.choosePageOption(LibraryAccessibilityID.menuExport, titled: "Export…") }
    }
  }

  @MainActor
  static func steps(_ subject: Subject) -> [Step] {
    subject.files.enumerated().map { index, file in
      Step("Export it as \(file.kind)", expected: "The file is made under its name, to save, share\(file.canBeShown ? " or look at" : "").") { context in
        if index == 0 {
          try context.waitForLaunch()
          try subject.open(context)
        } else {
          try context.closeExport()
        }
        try subject.openExport(context)
        try context.chooseFormat(file.kind, among: subject.kinds)
        try context.makeFile(file.kind, named: file.name)
      } assertions: { context in
        try context.requireFinishedFile(canBeShown: file.canBeShown)
      }
    }
  }

  @MainActor
  static func close(_ assertions: @escaping @MainActor (FlowContext) throws -> Void) -> Step {
    Step("Close the sheet", expected: "What was there before is on screen again.") { context in
      try context.closeExport()
    } assertions: { context in
      try assertions(context)
    }
  }
}
