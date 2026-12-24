import CoreGraphics
import FolioCore
import Foundation
import ImageIO
import Observation
import ShadowAppShell
import ShadowSync
import ShadowSyncRuntime

nonisolated enum AttachmentError: Error, Equatable {
  /// Sync is off on this device, so a file another device added cannot be fetched.
  case syncOff
  /// Sync is on but cannot run now, as while the storage cannot be reached.
  case syncUnavailable
  /// No device has uploaded the file yet, or it is gone.
  case missing
  case unreadable
}

/// The files that pages name: handed out at once when this device holds them, fetched through sync when it does not. Pictures are shrunk to what a view
/// shows, off the main actor, and kept while memory allows.
@MainActor
final class AttachmentStore {
  typealias Fetch = @Sendable (BlobID) async throws -> URL

  private let workspace: FolioWorkspace
  private let fetch: Fetch
  private let pictures = NSCache<NSString, Picture>()
  private var loading: [PictureKey: Task<CGImage, any Error>] = [:]

  init(workspace: FolioWorkspace, fetch: @escaping Fetch) {
    self.workspace = workspace
    self.fetch = fetch
    pictures.totalCostLimit = 192 * 1024 * 1024
  }

  convenience init(workspace: FolioWorkspace, sync: SyncRuntimes) {
    self.init(workspace: workspace) { blob in try await Self.fetch(blob, through: sync) }
  }

  func url(of file: FileReference) async throws -> URL {
    if let held = try await workspace.localURL(of: file.blob) { return held }
    return try await fetch(file.blob)
  }

  /// The file where a panel, a share sheet or Quick Look sees it under its own name; the copy is in a temporary folder of its own.
  func namedCopy(of file: FileReference) async throws -> URL {
    let source = try await url(of: file)
    return try await Self.copy(source, named: file.name)
  }

  func isHere(_ file: FileReference) async -> Bool {
    (try? await workspace.localURL(of: file.blob)) != nil
  }

  func cachedPicture(_ file: FileReference, longestSide: Int) -> CGImage? {
    pictures.object(forKey: PictureKey(blob: file.blob, side: longestSide).text as NSString)?.image
  }

  /// The picture upright and no longer than `longestSide` pixels.
  func picture(_ file: FileReference, longestSide: Int) async throws -> CGImage {
    let key = PictureKey(blob: file.blob, side: longestSide)
    if let held = pictures.object(forKey: key.text as NSString) { return held.image }
    if let running = loading[key] { return try await running.value }
    let task = Task {
      let url = try await url(of: file)
      return try await Self.shrunk(url, longestSide: longestSide)
    }
    loading[key] = task
    defer { loading[key] = nil }
    let image = try await task.value
    pictures.setObject(Picture(image), forKey: key.text as NSString, cost: image.bytesPerRow * image.height)
    return image
  }

  /// The sizes a view may ask for, so that resizing a window does not decode a picture again for every pixel.
  nonisolated static func side(for points: Double, scale: Double) -> Int {
    let wanted = points * scale
    return [128, 256, 512, 1024, 2048].first { Double($0) >= wanted } ?? 3072
  }

  private nonisolated static func fetch(_ blob: BlobID, through sync: SyncRuntimes) async throws -> URL {
    guard let runtime = await MainActor.run(body: { sync.runtime }) else { throw AttachmentError.syncOff }
    do throws(BlobError) {
      return try await runtime.fetchBlob(blob)
    } catch {
      switch error {
      case .notAttached:
        if case .detached? = await runtime.currentPhase { throw AttachmentError.syncOff }
        throw AttachmentError.syncUnavailable
      case .missing: throw AttachmentError.missing
      default: throw error
      }
    }
  }

  @concurrent
  private nonisolated static func shrunk(_ url: URL, longestSide: Int) async throws -> CGImage {
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: longestSide,
      kCGImageSourceShouldCacheImmediately: true,
    ]
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
      throw AttachmentError.unreadable
    }
    return image
  }

  @concurrent
  private nonisolated static func copy(_ source: URL, named name: String) async throws -> URL {
    let folder = FileManager.default.temporaryDirectory.appending(path: "Attachments/\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let safe = name.replacing("/", with: "-").replacing(":", with: "-")
    let target = folder.appending(path: safe.isEmpty || safe.hasPrefix(".") ? "Attachment\(safe)" : safe, directoryHint: .notDirectory)
    try FileManager.default.copyItem(at: source, to: target)
    return target
  }

  /// Copies made for sharing are of no use to a later launch.
  nonisolated static func clearLeftovers() {
    try? FileManager.default.removeItem(at: FileManager.default.temporaryDirectory.appending(path: "Attachments", directoryHint: .isDirectory))
  }

  private nonisolated struct PictureKey: Hashable {
    let blob: BlobID
    let side: Int

    var text: String { "\(blob.description)@\(side)" }
  }

  private nonisolated final class Picture: Sendable {
    let image: CGImage

    init(_ image: CGImage) {
      self.image = image
    }
  }
}
