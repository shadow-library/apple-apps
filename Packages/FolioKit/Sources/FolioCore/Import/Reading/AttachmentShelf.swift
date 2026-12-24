import Foundation
import ShadowCore
import ShadowSync
import Synchronization

/// Every attachment under an id that stands in for the one the workspace gives it, so that pages can name their files before anything is written.
final class AttachmentShelf: Sendable {
  struct Item: Sendable {
    let file: ImportFile
    var reference: FileReference
  }

  private static let domain = "\(FolioCore.identifier).import.attachment"

  private let references: [Int: FileReference]
  private let scratch: ImportScratch
  private let pictureName: String
  /// Pictures written into the text of a page, by the digest of what they are.
  private let embedded = Mutex<[String: Item]>([:])
  private let files: [ImportFile]

  init(_ files: [ImportFile], number: Int, record: ExportRecord?, limit: Int, scratch: ImportScratch, pictureName: String) {
    self.files = files
    self.scratch = scratch
    self.pictureName = pictureName
    var references = [Int: FileReference]()
    for (index, file) in files.enumerated() where file.bytes <= limit {
      let known = record?.files[file.path]
      switch file.kind {
      case .attachment(let type):
        references[index] = Self.reference("\(number)/\(index)", name: known.map(\.name) ?? file.name, type: known?.type ?? type, bytes: file.bytes, known)
      case .archive, .support:
        let type = FileType.identifier(ofSuffix: FileType.suffix(of: file.name)) ?? FileType.data
        references[index] = Self.reference("\(number)/\(index)", name: known.map(\.name) ?? file.name, type: known?.type ?? type, bytes: file.bytes, known)
      // A page's text can also be a file that another page keeps.
      default: if let known { references[index] = Self.reference("\(number)/\(index)", name: known.name, type: known.type, bytes: file.bytes, known) }
      }
    }
    self.references = references
  }

  private static func reference(_ name: String, name title: String, type: String, bytes: Int, _ known: FileReference?) -> FileReference {
    FileReference(blob: standIn(name), name: title, type: type, bytes: bytes, width: known?.width, height: known?.height)
  }

  private static func standIn(_ name: String) -> BlobID { BlobID(sha256Hex(Data("\(domain)|\(name)".utf8))) ?? .random() }

  subscript(file: Int) -> FileReference? { references[file] }

  /// The picture an address in the text itself holds.
  func picture(_ address: String) -> FileReference? {
    guard let comma = address.firstIndex(of: ",") else { return nil }
    let key = sha256Hex(Data(address.utf8))
    if let known = embedded.withLock({ $0[key] }) { return known.reference }
    let head = address[..<comma].lowercased()
    let body = String(address[address.index(after: comma)...])
    let data = head.hasSuffix(";base64") ? Data(base64Encoded: body, options: .ignoreUnknownCharacters) : body.removingPercentEncoding.map { Data($0.utf8) }
    guard let data, !data.isEmpty else { return nil }
    let type = FileType.identifier(ofContent: data) ?? (head.hasPrefix("data:image/svg") ? "public.svg-image" : nil)
    guard let type, FileType.isImage(type), let url = try? scratch.keep(data) else { return nil }
    return embedded.withLock { items in
      let name = "\(pictureName) \(items.count + 1).\(FileType.suffix(ofImage: type))"
      let reference = FileReference(blob: Self.standIn(key), name: name, type: type, bytes: data.count)
      items[key] = Item(file: ImportFile(path: name, source: .disk(url), bytes: data.count, kind: .attachment(type: type)), reference: reference)
      return reference
    }
  }

  /// What stands behind each id.
  var items: [BlobID: Item] {
    var items = Dictionary(uniqueKeysWithValues: references.map { ($1.blob, Item(file: files[$0], reference: $1)) })
    for item in embedded.withLock({ Array($0.values) }) { items[item.reference.blob] = item }
    return items
  }
}
