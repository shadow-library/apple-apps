import Foundation
import ShadowStore
import ShadowSyncS3
import Testing

@testable import ReaderCore

@Suite("Reader UI test private catalogs", TestTimeLimit.quick)
struct ReaderUITestPrivateCatalogTests {
  private struct Saved: CatalogCredentials {
    let credential: CatalogCredential?

    func credential(for source: UUID, at address: SourceURL) throws(CatalogError) -> CatalogCredential? { credential }
  }

  private static func index(of catalog: ReaderUITestPrivateCatalog, with credential: CatalogCredential?) async throws -> CatalogIndex? {
    let url = try #require(SourceURL(catalog.address))
    let client = try CatalogClient(source: UUID(), url: url, transport: ReaderUITestCatalogSite.shared, credentials: Saved(credential: credential))
    guard case .fetched(let index, _) = try await client.fetchIndex(validator: nil) else { return nil }
    return index
  }

  private static func code(of catalog: ReaderUITestPrivateCatalog, with credential: CatalogCredential?) async throws -> String? {
    do {
      _ = try await index(of: catalog, with: credential)
      return nil
    } catch let error as CatalogError {
      return error.code
    }
  }

  private static func keys(id: String = "made-up-key-id-00000000000000001", secret: String = "made-up-secret-access-key", region: String = "auto") throws -> CatalogCredential {
    .s3(try S3Credentials(accessKeyID: id, secretAccessKey: secret), region: region)
  }

  @Test("should answer each private catalog to its own credential")
  func shouldAnswerItsOwnCredential() async throws {
    for catalog in ReaderUITestPrivateCatalogs.all {
      let index = try #require(try await Self.index(of: catalog, with: catalog.credential))
      #expect(index.name == catalog.name)
      #expect(index.count == 1)
    }
  }

  @Test("should refuse any other keys, and a token, to the bucket")
  func shouldRefuseOtherKeys() async throws {
    let refused = [try Self.keys(id: "made-up-key-id-00000000000000002"), try Self.keys(secret: "another-made-up-secret"), try Self.keys(region: "eu-west-1")]
    #expect(try await Self.code(of: ReaderUITestPrivateCatalogs.r2, with: try Self.keys()) == nil)
    for credential in refused { #expect(try await Self.code(of: ReaderUITestPrivateCatalogs.r2, with: credential) == "catalog.key_rejected") }
    for credential in [nil, ReaderUITestPrivateCatalogs.gitHub.credential] {
      #expect(try await Self.code(of: ReaderUITestPrivateCatalogs.r2, with: credential) == "catalog.unauthorized")
    }
  }

  @Test("should refuse another token to the repository")
  func shouldRefuseAnotherToken() async throws {
    #expect(try await Self.code(of: ReaderUITestPrivateCatalogs.gitHub, with: .bearer("refused-github-token")) == "catalog.token_rejected")
  }

  @Test("should hold each moved catalog's credential for the address it had before")
  func shouldHoldMovedCredentials() async throws {
    let seeded = try await SeededLibrary.seed(.movedCatalogs)
    defer { seeded.tearDown() }
    let sources = try await seeded.stores.main.read { transaction in try SourceRecord.listing(in: transaction).entries.map(\.record) }
    let saved = ReaderUITestScenario.movedCatalogs.savedCredentials

    #expect(sources.map(\.url.text).sorted() == ReaderUITestPrivateCatalogs.all.map(\.address).sorted())
    #expect(Set(sources.map(\.id)) == Set(saved.keys))
    for source in sources {
      let credential = try #require(saved[source.id])
      #expect(throws: CatalogError.self) { try credential.credential(for: source.url) }
    }
  }
}
