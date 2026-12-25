import FolioCore
import Foundation
import UniformTypeIdentifiers

/// Files another app hands over as item providers. Loading starts at once, since a provider is good only while the drop is being answered. It answers on a thread of its
/// own, so nothing here belongs to the main actor.
nonisolated enum ProvidedFile {
  /// What to ask a provider for that brings a file.
  enum Part: Hashable {
    case content(UTType)
    /// It only says where the file is.
    case address
  }

  /// Nil for a provider that brings words, an address or blocks.
  static func source(of provider: NSItemProvider) -> IncomingFile? {
    guard let part = part(among: provider.registeredTypeIdentifiers.compactMap { UTType($0) }) else { return nil }
    let name = provider.suggestedName ?? ""
    let (stream, continuation) = AsyncThrowingStream.makeStream(of: IncomingFile.self)
    let refusal = AttachmentRefusal.unreadable(name: name)
    switch part {
    case .content(let type):
      _ = provider.loadFileRepresentation(for: type) { url, _, _ in
        if let url, let kept = try? keep(url, named: name) {
          continuation.yield(.temporary(kept))
          continuation.finish()
        } else {
          continuation.finish(throwing: refusal)
        }
      }
    case .address:
      _ = provider.loadObject(ofClass: URL.self) { @Sendable url, _ in
        if let url, url.isFileURL {
          continuation.yield(.file(url))
          continuation.finish()
        } else {
          continuation.finish(throwing: refusal)
        }
      }
    }
    return .promised {
      for try await source in stream { return source }
      throw refusal
    }
  }

  /// Whether it brings a file, and not only words that could be written into one.
  static func isFile(_ provider: NSItemProvider) -> Bool { part(among: provider.registeredTypeIdentifiers.compactMap { UTType($0) }) != nil }

  static func part(among types: [UTType]) -> Part? {
    guard !types.contains(BlockDropTypes.blocks) else { return nil }
    if let type = types.first(where: isFile) { return .content(type) }
    if types.contains(.fileURL) { return .address }
    // Words of another app come as plain text or HTML too. A text file, such as a table or Markdown, has its own type alone.
    guard !types.contains(where: ProvidedWords.isReadable) else { return nil }
    return types.first { $0.conforms(to: .text) }.map(Part.content)
  }

  private static func isFile(_ type: UTType) -> Bool {
    if type.conforms(to: .image) || type.conforms(to: .audiovisualContent) || type.conforms(to: .pdf) || type.conforms(to: .archive) { return true }
    return type.conforms(to: .content) && !type.conforms(to: .text) && !type.conforms(to: .url)
  }

  /// The file is the provider's own and goes when its handler returns.
  static func keep(_ url: URL, named name: String) throws -> URL {
    let folder = FileManager.default.temporaryDirectory.appending(path: "Attachments/\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let given = name.replacing("/", with: "-")
    let ending = url.pathExtension
    let file = given.isEmpty ? url.lastPathComponent : (given as NSString).pathExtension.isEmpty && !ending.isEmpty ? "\(given).\(ending)" : given
    let target = folder.appending(path: ArchiveName.local(file, fallback: "Attachment"), directoryHint: .notDirectory)
    try FileManager.default.copyItem(at: url, to: target)
    return target
  }
}

/// Several of them, as copied in Files on an iPad. Taking them again from the clipboard is another paste, so no two are equal.
nonisolated struct ProvidedFiles: Hashable {
  let sources: [IncomingFile]
  private let id = UUID()

  init?(_ sources: [IncomingFile]) {
    guard !sources.isEmpty else { return nil }
    self.sources = sources
  }

  static func == (one: ProvidedFiles, other: ProvidedFiles) -> Bool { one.id == other.id }
  func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

/// Words, an address or blocks of an item provider, already on their way.
nonisolated struct ProvidedWords {
  private let blocks: AsyncStream<Data>
  private let html: AsyncStream<Data>
  private let text: AsyncStream<Data>
  private let url: AsyncStream<Data>

  /// Nil for a provider that has none of them.
  init?(_ provider: NSItemProvider) {
    guard Self.types.contains(where: { provider.hasItemConformingToTypeIdentifier($0.identifier) }) else { return nil }
    blocks = Self.load(BlockDropTypes.blocks, from: provider)
    html = Self.load(.html, from: provider)
    text = Self.load(.utf8PlainText, from: provider)
    url = Self.load(.url, from: provider)
  }

  private static let types = [BlockDropTypes.blocks, .html, .utf8PlainText, .url]

  static func isReadable(_ type: UTType) -> Bool { types.contains { type.conforms(to: $0) } }

  func items() async -> PasteboardItems {
    var items = PasteboardItems()
    items.blocks = await Self.first(of: blocks)
    items.html = await Self.first(of: html)
    items.text = await Self.first(of: text).flatMap { String(data: $0, encoding: .utf8) }
    items.url = await Self.first(of: url).flatMap { URL(dataRepresentation: $0, relativeTo: nil)?.absoluteString }
    return items
  }

  private static func first(of stream: AsyncStream<Data>) async -> Data? {
    for await data in stream { return data }
    return nil
  }

  private static func load(_ type: UTType, from provider: NSItemProvider) -> AsyncStream<Data> {
    let (stream, continuation) = AsyncStream.makeStream(of: Data.self)
    guard provider.hasItemConformingToTypeIdentifier(type.identifier) else {
      continuation.finish()
      return stream
    }
    _ = provider.loadDataRepresentation(for: type) { data, _ in
      if let data { continuation.yield(data) }
      continuation.finish()
    }
    return stream
  }
}
