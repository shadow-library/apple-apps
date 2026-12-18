import Foundation
import ShadowCore

nonisolated struct AccrueExportFile: Codable, Equatable, Sendable {
  static let format = "com.shadow.apps.accrue.export"
  static let currentVersion = 1
  static let fileName = "accrue-export.json"
  static let receiptsFolder = "receipts"

  /// Sync's own bookkeeping (device directory, key floors, sealed key copies), which holds none of the owner's records.
  static let excludedKindPrefix = "_"

  let format: String
  let version: Int
  /// ISO 8601 in UTC, with milliseconds.
  let generatedAt: String
  let appVersion: String
  let registryVersion: Int
  let kinds: [Kind]
  let receiptImages: [ReceiptImage]

  enum Shape: String, Codable, Sendable {
    case record
    case appended
  }

  struct Kind: Codable, Equatable, Sendable {
    let kind: String
    let shape: Shape
    let entries: [Entry]
  }

  /// A record's merged fields or an appended item; a removed record keeps `removed: true`. `clock` is an appended item's kernel clock, whose order the
  /// refunds of an expense are read in.
  struct Entry: Codable, Equatable, Sendable {
    let key: String
    var fields: [String: JSONValue]?
    var item: [String: JSONValue]?
    var clock: String?
  }

  /// `file` is the image's path inside the archive, or nil when its blob is not on this device.
  struct ReceiptImage: Codable, Equatable, Sendable {
    let receipt: String
    let blob: String
    let contentType: String
    let byteCount: Int
    let file: String?
  }
}
