import Foundation
import ShadowStore
import ShadowSync
import Testing

@testable import FolioCore

@Suite("FolioSchema", TestTimeLimit.quick)
struct FolioSchemaTests {
  private static let frozen: [(path: String, version: Int)] = [("schema/registry-v1.json", 1)]

  @Test func shouldMatchTheFrozenRegistryDescription() throws {
    let current = try #require(Self.frozen.last)
    if ProcessInfo.processInfo.environment["FOLIO_REGISTRY_RECORD"] == "1", !FileManager.default.fileExists(atPath: Fixture.url(current.path).path(percentEncoded: false)) {
      try FolioSchema.registry.canonicalDescription().write(to: Fixture.url(current.path))
    }
    #expect(current.version == FolioSchema.version, "save the registry of version \(FolioSchema.version) beside v1 and add it to this list")
    #expect(
      FolioSchema.registry.canonicalDescription() == (try Fixture.data(current.path)),
      """
      The registry no longer matches Fixtures/\(current.path). A synced kind's shape or a field's rule never changes once shipped, and a kind or field is never \
      removed. To add kinds or fields, raise FolioSchema.version, save the new canonical description beside v1 and add it to this list.
      """)
  }

  @Test func shouldStayCompatibleWithEveryFrozenRegistry() throws {
    for (path, version) in Self.frozen {
      let frozen = try SchemaRegistry(canonicalDescription: try Fixture.data(path))
      #expect(frozen.version == version)
      #expect(FolioSchema.registry.incompatibilities(with: frozen) == [], "the registry cannot carry version \(version) additively")
    }
    #expect(FolioSchema.syncFloor <= FolioSchema.version)
  }

  @Test func shouldDeclareEveryKindInTheGeneralClass() {
    for kind in FolioKind.allCases {
      #expect(kind.rawValue.hasPrefix("fo_"))
      #expect(FolioSchema.registry[kind.entityKind]?.syncClass == .general)
      #expect(FolioKind(kind.entityKind) == kind)
    }
  }

  @Test func shouldPinTheNaturalKeyHashes() throws {
    let page = try #require(PageID("00000000-0000-7000-8000-000000000001"))
    let tag = try #require(TagID("00000000-0000-7000-8000-000000000002"))
    let property = try #require(PropertyID("00000000-0000-7000-8000-000000000003"))
    let keys: [(FolioKey, String)] = [
      (.pageTag(page, tag), "n:ba309990a873af77f1cc34e6d04ddcd859a36beb"),
      (.cell(row: page, property), "n:5c0d90b112c30556db3aabbefcba32b9cc7b44e5"),
      (.settings, "n:f8790bd5d22da791bc64341cc8f6d5970e6d72e0"),
    ]
    for (key, hash) in keys {
      #expect(key.ref.key.rawValue == hash)
      #expect(try FolioKey(stored: key.stored, of: key.ref) == key)
    }
  }

  @Test func shouldRefuseAKeyThatDoesNotHashToItsEntity() throws {
    let key = FolioKey.cell(row: .new(), .new())
    #expect(throws: FolioUnreadable.keyMismatch(key.ref)) { try FolioKey(stored: FolioKey.cell(row: .new(), .new()).stored, of: key.ref) }
  }
}
