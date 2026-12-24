import FolioCore
import Foundation
import UniformTypeIdentifiers

/// Files another app hands over as item providers. Loading starts at once, since a provider is good only while the drop is being answered. It answers on a thread of its
/// own, so nothing here belongs to the main actor.
nonisolated enum ProvidedFile {
  /// Nil for a provider that brings words, an address or blocks.
  static func source(of provider: NSItemProvider) -> IncomingFile? {
    let types = provider.registeredTypeIdentifiers.compactMap { UTType($0) }
    guard !types.contains(BlockDropTypes.blocks), let type = types.first(where: isFile) else { return nil }
    let name = provider.suggestedName ?? ""
    let (stream, continuation) = AsyncThrowingStream.makeStream(of: IncomingFile.self)
    _ = provider.loadFileRepresentation(for: type) { url, _, _ in
      if let url, let kept = try? keep(url, named: name) {
        continuation.yield(.temporary(kept))
        continuation.finish()
      } else {
        continuation.finish(throwing: AttachmentRefusal.unreadable(name: name))
      }
    }
    return .promised {
      for try await source in stream { return source }
      throw AttachmentRefusal.unreadable(name: name)
    }
  }

  private static func isFile(_ type: UTType) -> Bool {
    if type.conforms(to: .image) || type.conforms(to: .audiovisualContent) || type.conforms(to: .pdf) || type.conforms(to: .archive) || type.conforms(to: .fileURL) { return true }
    return type.conforms(to: .content) && !type.conforms(to: .text) && !type.conforms(to: .url)
  }

  /// The file is the provider's own and goes when its handler returns.
  static func keep(_ url: URL, named name: String) throws -> URL {
    let folder = FileManager.default.temporaryDirectory.appending(path: "Attachments/\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let given = name.replacing("/", with: "-")
    let ending = url.pathExtension
    let file = given.isEmpty ? url.lastPathComponent : (given as NSString).pathExtension.isEmpty && !ending.isEmpty ? "\(given).\(ending)" : given
    let target = folder.appending(path: file, directoryHint: .notDirectory)
    try FileManager.default.copyItem(at: url, to: target)
    return target
  }
}

/// Words, an address or blocks of an item provider, already on their way.
nonisolated struct ProvidedWords {
  private let blocks: AsyncStream<Data>
  private let html: AsyncStream<Data>
  private let text: AsyncStream<Data>
  private let url: AsyncStream<Data>

  init(_ provider: NSItemProvider) {
    blocks = Self.load(BlockDropTypes.blocks, from: provider)
    html = Self.load(.html, from: provider)
    text = Self.load(.utf8PlainText, from: provider)
    url = Self.load(.url, from: provider)
  }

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
