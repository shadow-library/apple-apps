import Foundation
import ReaderCore
import Testing

@testable import Reader

#if os(iOS)
  import UIKit
#endif

@Suite("Where a catalog lives", TestTimeLimit.quick)
@MainActor
struct CatalogPlaceTests {
  private static func url(_ form: CatalogS3Form) throws -> SourceURL { try form.target().url }

  @Test("should name the service, bucket and folder, or the repository, that a saved address tells")
  func shouldReadAPlace() throws {
    let cases: [(SourceURL, [String], String)] = [
      (try Self.url(KeyFixture.form(.cloudflare)), ["Cloudflare R2"], "novels/reader"),
      (try Self.url(KeyFixture.form(.cloudflare) { $0.jurisdiction = .eu }), ["Cloudflare R2", "European Union"], "novels/reader"),
      (try Self.url(KeyFixture.form(.amazon) { $0.folder = "" }), ["Amazon S3"], "novels"),
      (try Self.url(KeyFixture.form(.google)), ["Google Cloud or Firebase"], "novels/reader"),
      (try Self.url(KeyFixture.form(.other)), [], "s3.example.com/novels/reader"),
      (try CatalogFixture.url(GitHubFixture.address), ["GitHub"], "ines/novels/main/library"),
      (try CatalogFixture.url("https://catalog.example.org/library/"), [], "catalog.example.org/library"),
      (try CatalogFixture.url("http://localhost:8080/"), [], "http://localhost:8080"),
    ]
    for (url, service, address) in cases {
      let place = SourceText.place(url)
      #expect(place.service == service, "\(url.text)")
      #expect(place.address == address, "\(url.text)")
    }
  }

  @Test("should tell two buckets, folders or jurisdictions of one account apart")
  func shouldTellCatalogsOfOneAccountApart() throws {
    let forms = [
      KeyFixture.form(.cloudflare), KeyFixture.form(.cloudflare) { $0.bucket = "poems" }, KeyFixture.form(.cloudflare) { $0.folder = "drafts" },
      KeyFixture.form(.cloudflare) { $0.jurisdiction = .eu },
    ]
    let shown = try forms.map { form in
      let place = SourceText.place(try Self.url(form))
      return (place.service + [place.address]).joined(separator: " ")
    }
    #expect(Set(shown).count == forms.count)
  }

  @Test("should let an address wrap anywhere without changing a character of it")
  func shouldKeepAnAddressExact() {
    let address = "https://0123456789abcdef.r2.cloudflarestorage.com/novels/"
    let breakable = CatalogAddress.breakable(address)
    #expect(breakable.replacingOccurrences(of: "\u{200B}", with: "") == address)
    #expect(breakable.split(separator: "\u{200B}").allSatisfy { $0.count == 1 })
  }

  @Test("should move the Next key through every field a form asks for, in order")
  func shouldOrderFields() throws {
    let keys: [CatalogField] = [.bucket, .folder, .accessKeyID, .secretAccessKey]
    #expect(KeyFixture.form(.amazon).fields == [.region] + keys)
    #expect(KeyFixture.form(.cloudflare).fields == [.account] + keys)
    #expect(KeyFixture.form(.google).fields == keys)
    #expect(KeyFixture.form(.other).fields == [.endpoint, .region] + keys)
    for provider in CatalogS3Form.Provider.allCases {
      var form = CatalogS3Form()
      form.provider = provider
      #expect(form.missing == form.fields.filter { $0 != .folder })
    }
    let github = SourceAccess(url: try CatalogFixture.url(GitHubFixture.address), state: .absent)
    #expect(SourceAccessForm().fields(for: github) == [.token])
  }

  #if os(iOS)
    @Test("should leave the window empty, and show its text again if it comes back")
    func shouldEmptyASecretFieldThatLeaves() throws {
      let window = UIWindow()
      let field = LeavingEmptyTextField()
      field.current = { "made-up-secret" }
      window.addSubview(field)
      #expect(field.text == "made-up-secret")
      field.removeFromSuperview()
      #expect(field.text?.isEmpty != false)
      window.addSubview(field)
      #expect(field.text == "made-up-secret")
    }
  #endif
}
