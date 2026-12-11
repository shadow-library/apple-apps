import Foundation
import ShadowSyncS3
import Testing

@testable import ReaderCore

@Suite("S3CatalogLocation", TestTimeLimit.quick)
struct S3CatalogLocationTests {
  private typealias Location = S3CatalogLocation

  private static let account = "0123456789abcdef0123456789abcdef"

  private static func other(_ endpoint: String, region: String = "us-east-1", _ addressing: S3Configuration.AddressingStyle) throws -> Location.Provider {
    .other(endpoint: try #require(URL(string: endpoint)), region: region, addressing: addressing)
  }

  private static func failure(_ provider: Location.Provider, bucket: String = "novels", folder: String = "") -> String? {
    do throws(S3ConfigurationError) {
      _ = try Location(provider: provider, bucket: bucket, folder: folder)
      return nil
    } catch {
      return error.code
    }
  }

  @Test func shouldAddressABucketAsEachProviderServesIt() throws {
    let cases: [(Location.Provider, String, String, String, String)] = [
      (.amazon(region: "eu-west-1"), "novels", "shared/reader", "https://novels.s3.eu-west-1.amazonaws.com/shared/reader/", "eu-west-1"),
      (.amazon(region: "eu-west-1"), "novels", "", "https://novels.s3.eu-west-1.amazonaws.com/", "eu-west-1"),
      (.amazon(region: "eu-west-1"), "novels.example", "reader", "https://s3.eu-west-1.amazonaws.com/novels.example/reader/", "eu-west-1"),
      (.cloudflare(account: Self.account, jurisdiction: .automatic), "novels", "", "https://\(Self.account).r2.cloudflarestorage.com/novels/", "auto"),
      (.cloudflare(account: Self.account.uppercased(), jurisdiction: .eu), "novels", "a", "https://\(Self.account).eu.r2.cloudflarestorage.com/novels/a/", "auto"),
      (.cloudflare(account: Self.account, jurisdiction: .us), "novels", "", "https://\(Self.account).us.r2.cloudflarestorage.com/novels/", "auto"),
      (.cloudflare(account: Self.account, jurisdiction: .fedramp), "novels", "", "https://\(Self.account).fedramp.r2.cloudflarestorage.com/novels/", "auto"),
      (.google, "my-app.firebasestorage.app", "reader", "https://storage.googleapis.com/my-app.firebasestorage.app/reader/", "auto"),
      (try Self.other("https://S3.Example.com:9443/", .virtualHosted), "novels", "/reader/", "https://novels.s3.example.com:9443/reader/", "us-east-1"),
      (try Self.other("https://s3.example.com:443", region: "garage", .path), "novels", "reader", "https://s3.example.com/novels/reader/", "garage"),
      (try Self.other("http://localhost:9000", .path), "novels", "", "http://localhost:9000/novels/", "us-east-1"),
      (try Self.other("http://[::1]:9000", .path), "novels", "", "http://[::1]:9000/novels/", "us-east-1"),
    ]
    for (provider, bucket, folder, address, region) in cases {
      let location = try Location(provider: provider, bucket: bucket, folder: folder)
      #expect(location.url.text == address)
      #expect(location.region == region)
      #expect(try CatalogOrigin(location.url).index.absoluteString == address + "index.json")
    }
  }

  @Test func shouldNameTheInputThatIsWrong() throws {
    let amazon = Location.Provider.amazon(region: "eu-west-1")
    #expect(Self.failure(amazon) == nil)
    for region in ["", "EU-WEST-1", "eu west", "evil.example/"] { #expect(Self.failure(.amazon(region: region)) == "s3.invalid_region", "\(region)") }
    for account in ["", "abc", Self.account + "0", "evil.example/\(Self.account)", String(Self.account.dropLast()) + "."] {
      #expect(Self.failure(.cloudflare(account: account, jurisdiction: .automatic)) == "s3.invalid_endpoint", "\(account)")
    }
    for bucket in ["", "No", "novels/..", "a_b", "10.0.0.1"] { #expect(Self.failure(amazon, bucket: bucket) == "s3.invalid_bucket", "\(bucket)") }
    for folder in ["a//b", "../x", "a/./b", "with space", "a?b", "a%2Fb"] { #expect(Self.failure(amazon, folder: folder) == "s3.invalid_key_prefix", "\(folder)") }
    #expect(Self.failure(try Self.other("http://s3.example.com", .path)) == "s3.insecure_endpoint")
    #expect(Self.failure(try Self.other("https://user:pw@s3.example.com", .path)) == "s3.invalid_endpoint")
    #expect(Self.failure(try Self.other("https://s3.example.com/novels", .path)) == "s3.invalid_endpoint")
    #expect(Self.failure(try Self.other("https://10.0.0.5", .virtualHosted)) == "s3.invalid_endpoint")
    #expect(Self.failure(try Self.other("https://s3.example.com", .virtualHosted), bucket: "novels.example") == "s3.dotted_bucket_needs_path_style")
  }

  @Test func shouldReadTheRegionBackFromAnAddressItBuilt() throws {
    let known: [(Location.Provider, String, Location.Service)] = [
      (.amazon(region: "eu-west-1"), "novels", .amazon(region: "eu-west-1")), (.amazon(region: "us-gov-west-1"), "novels.example", .amazon(region: "us-gov-west-1")),
      (.cloudflare(account: Self.account, jurisdiction: .automatic), "novels", .cloudflare), (.cloudflare(account: Self.account, jurisdiction: .eu), "novels", .cloudflare),
      (.google, "my-app.firebasestorage.app", .google),
    ]
    for (provider, bucket, service) in known {
      let location = try Location(provider: provider, bucket: bucket, folder: "reader")
      #expect(Location.Service(serving: location.url) == service)
      #expect(Location.Service(serving: location.url)?.region == location.region)
    }
  }

  @Test func shouldReadTheBucketAndFolderBackFromAnAddressItBuilt() throws {
    let known: [(Location.Provider, String, Location.Jurisdiction)] = [
      (.amazon(region: "eu-west-1"), "novels", .automatic), (.amazon(region: "eu-west-1"), "novels.example", .automatic),
      (.cloudflare(account: Self.account, jurisdiction: .automatic), "novels", .automatic), (.cloudflare(account: Self.account, jurisdiction: .eu), "novels", .eu),
      (.google, "my-app.firebasestorage.app", .automatic),
    ]
    for (provider, bucket, jurisdiction) in known {
      for folder in ["", "reader", "shared/reader"] {
        let place = try #require(Location.Place(serving: try Location(provider: provider, bucket: bucket, folder: folder).url))
        #expect(place.bucket == bucket)
        #expect(place.folder == folder)
        #expect(place.jurisdiction == jurisdiction)
      }
    }
    let address = try #require(SourceURL("https://novels.storage.googleapis.com/reader/"))
    let virtualHosted = try #require(Location.Place(serving: address))
    #expect([virtualHosted.bucket, virtualHosted.folder] == ["novels", "reader"])
  }

  @Test func shouldNameNoBucketWhereTheAddressDoesNotSay() throws {
    let addresses = [
      "https://s3.example.com/novels/", "https://catalog.example.org/library/", "https://\(Self.account).r2.cloudflarestorage.com/", "https://storage.googleapis.com/",
      "https://novels.\(Self.account).r2.cloudflarestorage.com/reader/", "https://\(Self.account).automatic.r2.cloudflarestorage.com/novels/",
      "https://\(Self.account).mars.r2.cloudflarestorage.com/novels/", "https://\(Self.account).r2.cloudflarestorage.com.evil.example/novels/",
    ]
    for address in addresses { #expect(Location.Place(serving: try #require(SourceURL(address))) == nil, "\(address)") }
  }

  @Test func shouldAskForTheRegionOfAnAddressThatDoesNotSay() throws {
    let addresses = [
      "https://s3.example.com/novels/", "https://novels.s3.amazonaws.com/", "https://novels.s3.dualstack.eu-west-1.amazonaws.com/",
      "https://novels.s3.cn-north-1.amazonaws.com.cn/",
      "https://s3.eu-west-1.amazonaws.com.evil.example/", "https://evil-amazonaws.com/", "https://evilstorage.googleapis.com/", "https://s3.eu-west-1.amazonaws.com:9000/novels/",
      "http://localhost:9000/novels/", "https://catalog.example.org/library/",
    ]
    for address in addresses { #expect(Location.Service(serving: try #require(SourceURL(address))) == nil, "\(address)") }
  }

  @Test func shouldLeaveRoomForTheLongestCatalogPath() {
    #expect(S3Configuration.maxKeyPrefixUTF8Length + 1 + CatalogLimits.pathBytes <= S3Configuration.maxKeyUTF8Length)
  }
}
