import FolioCore
import Foundation
import UniformTypeIdentifiers

/// Files dropped from outside, for an import or a cell. Every load starts with the value, since a provider is good only while the drop is being answered.
nonisolated struct DroppedFiles {
  typealias Load = (NSItemProvider, @escaping @Sendable (URL?) -> Void) -> Void

  private struct File {
    let name: String
    let arrival: AsyncStream<URL>
  }

  /// What a drag of the app itself carries: blocks, which come with a page too, and rows, which offer their titles as text.
  private static let own = [BlockClipboard.format, UTType.folioRows.identifier]

  private let files: [File]

  var count: Int { files.count }

  /// Nil for a drop without a file, as when a page, a block or a row of this app is dragged.
  init?(_ providers: [NSItemProvider], load: Load = Self.load) {
    files = providers.filter { !$0.registeredTypeIdentifiers.contains(where: Self.own.contains) }.map { provider in
      let (arrival, feed) = AsyncStream.makeStream(of: URL.self)
      load(provider) { url in
        if let url { feed.yield(url) }
        feed.finish()
      }
      return File(name: provider.suggestedName ?? "", arrival: arrival)
    }
    if files.isEmpty { return nil }
  }

  /// In the order they were dropped. For one that could not be handed over it is an address nothing is at, so that the import names it with the others it cannot read.
  func urls() async -> [URL] {
    var urls = [URL]()
    for file in files {
      var arrived: URL?
      for await url in file.arrival { arrived = url }
      let name = file.name.isEmpty ? String(localized: "Unnamed file", table: "Import") : file.name.replacing("/", with: "-")
      urls.append(arrived ?? Self.folder().appending(path: name, directoryHint: .notDirectory))
    }
    return urls
  }

  /// One of its own for each file, which `ImportFiles` deletes with it.
  private static func folder() -> URL { FileManager.default.temporaryDirectory.appending(path: "Dropped/\(UUID().uuidString)", directoryHint: .isDirectory) }

  #if os(macOS)
    static let types: [UTType] = [.fileURL]

    private static func load(_ provider: NSItemProvider, _ answer: @escaping @Sendable (URL?) -> Void) {
      _ = provider.loadObject(ofClass: URL.self) { @Sendable url, _ in answer(url.flatMap { $0.isFileURL ? $0 : nil }) }
    }
  #else
    /// Another app hands over a file by what is in it, not by its place. A link is no content.
    static let types: [UTType] = [
      UTType(exportedAs: "com.shadow.apps.folio.backup"), UTType(exportedAs: "com.shadow.apps.folio.pages"), .zip, .folder, .html, .commaSeparatedText,
      .tabSeparatedText, .plainText, .image, .audiovisualContent, .pdf, .archive, .content,
    ]

    private static func load(_ provider: NSItemProvider, _ answer: @escaping @Sendable (URL?) -> Void) {
      let offered = provider.registeredTypeIdentifiers.compactMap { UTType($0) }
      guard let type = types.lazy.compactMap({ wanted in offered.first { $0.conforms(to: wanted) } }).first else { return answer(nil) }
      _ = provider.loadFileRepresentation(for: type, openInPlace: false) { @Sendable file, _, _ in answer(file.flatMap(kept)) }
    }

    /// The file is only lent until the system's callback returns.
    private static func kept(_ file: URL) -> URL? {
      let folder = folder()
      let copy = folder.appending(path: file.lastPathComponent)
      do {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: file, to: copy)
        return copy
      } catch {
        try? FileManager.default.removeItem(at: folder)
        return nil
      }
    }
  #endif
}
