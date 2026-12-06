import Foundation
import ReaderCore
import Testing

@testable import Reader

@Suite("CatalogReportLink", TestTimeLimit.quick)
struct CatalogReportLinkTests {
  private func link(_ contact: String) throws -> CatalogReportLink? {
    CatalogReportLink.make(contact: contact, novel: try CatalogFixture.novel("glass-stair"), title: "The Glass Stair", catalog: try CatalogFixture.url())
  }

  @Test("should write a fresh email holding only the contact's address and the novel's details")
  func shouldBuildEmail() throws {
    for contact in ["editor@example.org", "mailto:editor@example.org", "MAILTO:editor@example.org?cc=all@example.org&body=hi"] {
      guard case .email(let address, let url) = try link(contact) else {
        Issue.record("expected an email for \(contact)")
        continue
      }
      #expect(address == "editor@example.org")
      let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
      #expect(components.scheme == "mailto")
      #expect(components.path == "editor@example.org")
      #expect(components.queryItems?.map(\.name) == ["subject", "body"])
      #expect(components.queryItems?.last?.value?.contains("glass-stair") == true)
      #expect(!url.absoluteString.contains("cc="))
    }
  }

  @Test("should open only an https page, without its user name or fragment")
  func shouldBuildWebLinks() throws {
    guard case .web(let host, let url) = try link("https://Reports.Example.org:443/novels?about=1#form") else {
      Issue.record("expected a web link")
      return
    }
    #expect(host == "reports.example.org")
    #expect(url.absoluteString == "https://reports.example.org/novels?about=1")
  }

  @Test("should show a look-alike email domain as punycode")
  func shouldExposeHomographs() throws {
    guard case .email(let address, _) = try link("abuse@p\u{0430}ypal.com") else {
      Issue.record("expected an email")
      return
    }
    #expect(address == "abuse@xn--pypal-4ve.com")
  }

  @Test(
    "should refuse any contact that is not an email address or an https page",
    arguments: [
      "", "Write to the editor", "http://reports.example.org/", "javascript:alert(1)", "javascript:alert@x.org", "tel:+15551234567",
      "https://user:pw@reports.example.org/", "ftp://reports.example.org/", "editor@localhost", "a b@example.org", "@example.org", "editor@@example.org",
      "data:text/html,hi",
    ])
  func shouldRefuse(contact: String) throws {
    #expect(try link(contact) == nil)
  }
}
