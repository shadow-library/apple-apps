#if DEBUG
  import AccrueCore
  import Foundation
  import ShadowAppShell

  /// Debug builds only: under a UI test, "Choose File…" hands `ExpenseImportModel` this file, since a flow cannot drive the system's file picker: two euro
  /// expenses, one in Swiss francs, which no scenario budgets, and one that cannot be read.
  nonisolated enum AccrueUITestImportSource {
    static let name = "accrue-expenses.json"

    static var directory: URL {
      FileManager.default.temporaryDirectory.appending(path: "\(AppIdentity.accrue.id)\(UITestMode.defaultsSuffix).import-source", directoryHint: .isDirectory)
    }

    static func file(for context: AccrueScreenContext) async -> Result<URL, any Error> {
      do {
        let today = try await context.today().date
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appending(path: name, directoryHint: .notDirectory)
        try Data(json(today: today).utf8).write(to: url, options: .atomic)
        return .success(url)
      } catch {
        return .failure(error)
      }
    }

    static func json(today: LocalDate) -> String {
      """
      {
        "format": "\(ExpenseImportFormat.identifier)",
        "version": \(ExpenseImportFormat.version),
        "expenses": [
          { "reference": "uitest-1", "date": "\(today)", "amount": "41.37", "currency": "EUR", "category": "groceries", "merchant": "Imported Market" },
          { "reference": "uitest-2", "date": "\(today)", "amount": "7.61", "currency": "EUR", "category": "transport", "merchant": "Imported Tram" },
          { "reference": "uitest-3", "date": "\(today)", "amount": "18.90", "currency": "CHF", "merchant": "Imported Kiosk" },
          { "reference": "uitest-4", "date": "\(today)", "amount": "0", "currency": "EUR", "merchant": "Imported Nothing" }
        ]
      }
      """
    }
  }
#endif
