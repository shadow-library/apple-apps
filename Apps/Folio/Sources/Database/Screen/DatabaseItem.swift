import CoreTransferable
import FolioCore
import Foundation
import UniformTypeIdentifiers

extension UTType {
  /// A view or a property while it is dragged to another place among its own. It means nothing outside this app.
  nonisolated static let folioDatabaseItem = UTType(exportedAs: "com.shadow.apps.folio.database-item", conformingTo: .data)
}

nonisolated enum DatabaseItem: Hashable, Codable, Transferable {
  case view(ViewID)
  case property(PropertyID)

  static var transferRepresentation: some TransferRepresentation { CodableRepresentation(contentType: .folioDatabaseItem) }

  init(from decoder: any Decoder) throws {
    let text = try decoder.singleValueContainer().decode(String.self)
    let parts = text.split(separator: "/", maxSplits: 1).map(String.init)
    switch (parts.first, parts.last) {
    case ("view", let id?):
      if let id = ViewID(id) {
        self = .view(id)
        return
      }
    case ("property", let id?):
      if let id = PropertyID(id) {
        self = .property(id)
        return
      }
    default: break
    }
    throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Not an item of a database"))
  }

  func encode(to encoder: any Encoder) throws {
    var container = encoder.singleValueContainer()
    switch self {
    case .view(let id): try container.encode("view/" + id.text)
    case .property(let id): try container.encode("property/" + id.text)
    }
  }
}
