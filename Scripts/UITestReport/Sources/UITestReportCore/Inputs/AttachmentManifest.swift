import Foundation

/// The `manifest.json` that `xcrun xcresulttool export attachments` writes beside the exported files; tests without kept attachments are absent.
public struct AttachmentManifestEntry: Decodable, Equatable, Sendable {
  public struct Attachment: Decodable, Equatable, Sendable {
    public var exportedFileName: String
    public var suggestedHumanReadableName: String?
    public var timestamp: Double?
    public var deviceName: String?
    public var isAssociatedWithFailure: Bool?

    public init(exportedFileName: String, suggestedHumanReadableName: String?, timestamp: Double?, deviceName: String? = nil, isAssociatedWithFailure: Bool? = nil) {
      self.exportedFileName = exportedFileName
      self.suggestedHumanReadableName = suggestedHumanReadableName
      self.timestamp = timestamp
      self.deviceName = deviceName
      self.isAssociatedWithFailure = isAssociatedWithFailure
    }

    public enum Kind: Equatable, Sendable {
      case video
      case image
      case flowManifest
      case other
    }

    public var kind: Kind {
      let fileExtension = URL(filePath: exportedFileName).pathExtension.lowercased()
      switch fileExtension {
      case "mp4", "mov", "m4v": return .video
      case "png", "jpg", "jpeg", "heic": return .image
      case "json" where baseName.hasSuffix(FlowManifestRecord.attachmentName) || baseName.hasSuffix("flow-manifest"): return .flowManifest
      default: return .other
      }
    }

    public var instant: Date? { timestamp.map { Date(timeIntervalSince1970: $0) } }

    /// The attachment's own name: xcresulttool's `<name>_<n>_<UUID>.<ext>` without the counter, the UUID or the repeated extension.
    public var baseName: String {
      var name = suggestedHumanReadableName ?? exportedFileName
      let fileExtension = URL(filePath: name).pathExtension
      if !fileExtension.isEmpty { name = String(name.dropLast(fileExtension.count + 1)) }
      if let separator = name.lastIndex(of: "_"), UUID(uuidString: String(name[name.index(after: separator)...])) != nil { name = String(name[..<separator]) }
      if let separator = name.lastIndex(of: "_"), !name[name.index(after: separator)...].isEmpty, name[name.index(after: separator)...].allSatisfy(\.isASCIIDigit) {
        name = String(name[..<separator])
      }
      return name
    }

    public func isScreenshot(named name: String) -> Bool {
      guard kind == .image else { return false }
      let base = Self.droppingImageExtension(baseName)
      let expected = Self.droppingImageExtension(name)
      guard let slash = expected.lastIndex(of: "/") else { return base == expected }
      let folder = expected[..<slash]
      let step = expected[expected.index(after: slash)...]
      return Self.folderSeparators.contains { base == "\(folder)\($0)\(step)" }
    }

    private static let folderSeparators = ["", "/", "_", "-", " ", ":"]
    private static let imageExtensions = [".png", ".jpg", ".jpeg"]

    private static func droppingImageExtension(_ name: String) -> String {
      guard let suffix = imageExtensions.first(where: { name.lowercased().hasSuffix($0) }) else { return name }
      return String(name.dropLast(suffix.count))
    }
  }

  public var testIdentifier: String
  public var attachments: [Attachment]

  public init(testIdentifier: String, attachments: [Attachment]) {
    self.testIdentifier = testIdentifier
    self.attachments = attachments
  }

  public static func decode(_ data: Data) throws(ReportError) -> [AttachmentManifestEntry] {
    do {
      return try JSONDecoder().decode([AttachmentManifestEntry].self, from: data)
    } catch {
      throw .unreadableAttachmentManifest(String(describing: error))
    }
  }
}
