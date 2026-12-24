#if DEBUG
  import Foundation
  import ShadowAppShell

  /// Debug builds only: under a UI test, "Choose Files…" and "Choose Folder…" hand the import these, since a flow cannot drive the system's file picker. They hold a link
  /// to follow, one that leads nowhere, a picture, tags and dates that can be read in two ways.
  nonisolated enum FolioUITestImportSource {
    private static var directory: URL {
      FileManager.default.temporaryDirectory.appending(path: "\(AppIdentity.folio.id)\(UITestMode.defaultsSuffix).import-source", directoryHint: .isDirectory)
    }

    static func urls(_ pick: ImportChooser.Pick) throws -> [URL] {
      switch pick {
      case .files: try ["Reading List.md", "Groceries.csv"].map { try write($0, in: "Files") }
      case .folder:
        try {
          for name in ["Lisbon.md", "Packing.md", "Costs.csv", "images/tile.png"] { _ = try write(name, in: "Travel Notes") }
          return [directory.appending(path: "Travel Notes", directoryHint: .isDirectory)]
        }()
      }
    }

    private static func write(_ name: String, in folder: String) throws -> URL {
      let url = directory.appending(path: "\(folder)/\(name)", directoryHint: .notDirectory)
      try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
      try content(of: name).write(to: url, options: .atomic)
      return url
    }

    private static func content(of name: String) -> Data {
      switch name {
      case "Reading List.md": Data("# Reading List\n\n- [ ] The Sea Atlas\n- [x] Letters from Home\n".utf8)
      case "Groceries.csv": Data("Item,Amount,Bought\nBread,2,Yes\nTomatoes,6,No\nTea,1,Yes\n".utf8)
      case "Lisbon.md":
        Data(
          """
          ---
          title: Lisbon
          tags: [travel, portugal]
          ---
          ## Before we go

          What goes into the bag is in [Packing](Packing.md), and the tickets are in [Tickets](Tickets.md).

          ![A blue tile](images/tile.png)
          """.utf8)
      case "Packing.md": Data("# Packing\n\n- [ ] Passport\n- [ ] Rain jacket\n".utf8)
      case "Costs.csv": Data("Name,Date,Cost\nTrain,3/9/2026,24.50\nHotel,4/10/2026,312\n".utf8)
      default: Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==") ?? Data()
      }
    }
  }
#endif
