import Foundation
import ShadowSyncS3
import Testing

@Suite("S3RequestSigner", TestTimeLimit.quick)
struct S3RequestSignerTests {
  private static let instant = Date(timeIntervalSince1970: 1_369_353_600)
  private static let keyID = "AKIAIOSFODNN7EXAMPLE"
  private static let secret = "wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY"
  private static let generic = ["User-Agent": "novel-catalog", "Accept-Language": "en", "Accept-Encoding": "identity", "If-None-Match": "\"a  b\""]

  private static func signer(sessionToken: String? = nil, region: String = "us-east-1") throws -> S3RequestSigner {
    try S3RequestSigner(credentials: S3Credentials(accessKeyID: keyID, secretAccessKey: secret, sessionToken: sessionToken), region: region)
  }

  private static func request(_ text: String, headers: [String: String] = [:]) throws -> URLRequest {
    var request = URLRequest(url: try #require(URL(string: text)))
    for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
    return request
  }

  private static func sign(_ text: String, headers: [String: String] = [:]) throws -> URLRequest {
    try signer().sign(try request(text, headers: headers), at: instant)
  }

  private static func authorization(_ names: String, _ signature: String) -> String {
    "AWS4-HMAC-SHA256 Credential=\(keyID)/20130524/us-east-1/s3/aws4_request,SignedHeaders=\(names),Signature=\(signature)"
  }

  @Test("should reproduce the AWS GetObject example whatever generic and conditional headers ride along unsigned")
  func signsGetObjectExample() throws {
    let expected = Self.authorization("host;range;x-amz-content-sha256;x-amz-date", "f0e8bdb87c964420e857bd35b5d6ed310bd44f0170aba48dd91039c6036bdb41")
    for extra in [[:], Self.generic] {
      let headers = extra.merging(["Range": "bytes=0-9"]) { $1 }
      let signed = try Self.sign("https://examplebucket.s3.amazonaws.com/test.txt", headers: headers)

      #expect(signed.value(forHTTPHeaderField: "Authorization") == expected)
      #expect(signed.value(forHTTPHeaderField: "x-amz-date") == "20130524T000000Z")
      #expect(signed.value(forHTTPHeaderField: "x-amz-content-sha256") == "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
      for (name, value) in headers { #expect(signed.value(forHTTPHeaderField: name) == value) }
    }
  }

  @Test("should reproduce the AWS query examples, sending the query as it is signed")
  func signsQueryExamples() throws {
    let names = "host;x-amz-content-sha256;x-amz-date"
    let listing = try Self.sign("https://examplebucket.s3.amazonaws.com/?prefix=J&max-keys=2")
    let lifecycle = try Self.sign("https://examplebucket.s3.amazonaws.com?lifecycle")

    #expect(listing.value(forHTTPHeaderField: "Authorization") == Self.authorization(names, "34b48302e7b5fa45bde8084f4b7868a86f0a534bc59db6670ed5711ef69dc6f7"))
    #expect(listing.url?.absoluteString == "https://examplebucket.s3.amazonaws.com/?max-keys=2&prefix=J")
    #expect(lifecycle.value(forHTTPHeaderField: "Authorization") == Self.authorization(names, "fea454ca298b7da1c68078a5d1bdbfbbe0d65c699e0f91ac7a200a0136783543"))
    #expect(lifecycle.url?.absoluteString == "https://examplebucket.s3.amazonaws.com/?lifecycle=")
  }

  @Test(
    "should send the address in the encoding it signs",
    arguments: [
      ("https://H.example/a(b)/c+d/~x//y", "https://h.example/a%28b%29/c%2Bd/~x//y"),
      ("https://h.example/%c3%bc/%7Ex/%24", "https://h.example/%C3%BC/~x/%24"),
      ("https://h.example/100%25/%2520", "https://h.example/100%25/%2520"),
      ("https://h.example", "https://h.example/"),
      ("https://h.example/k?a=1%2f2&b=x+y&a=0", "https://h.example/k?a=0&a=1%2F2&b=x%2By"),
      ("https://h.example:443/k", "https://h.example/k"),
      ("http://localhost:80/k", "http://localhost/k"),
      ("https://h.example:9443/k", "https://h.example:9443/k"),
      ("http://[::1]:9000/k", "http://[::1]:9000/k"),
    ])
  func sendsWhatItSigns(text: String, sent: String) throws {
    let signed = try Self.sign(text)

    #expect(signed.url?.absoluteString == sent)
    #expect(signed.value(forHTTPHeaderField: "Authorization") == (try Self.sign(sent)).value(forHTTPHeaderField: "Authorization"))
  }

  @Test("should sign the host with its port unless it is the scheme's own")
  func signsThePort() throws {
    let names = "host;x-amz-content-sha256;x-amz-date"
    func authorization(_ text: String) throws -> String? { try Self.sign(text).value(forHTTPHeaderField: "Authorization") }

    #expect(try authorization("https://h.example:443/k") == authorization("https://h.example/k"))
    #expect(try authorization("https://h.example:9443/k") != authorization("https://h.example/k"))
    #expect(try authorization("http://[::1]:9000/k") == Self.authorization(names, "592bd45297dd192de852229b88d44d60de4fb1dca0e0627d0c4be9d784dca1df"))
    #expect(try authorization("https://h.example:9443/a(b)/%c3%bc") == Self.authorization(names, "a8a239036fe0cdf4dbf1fa7ddbc5126256a1d7ea6cdc7ab94902f49a696f4fd1"))
  }

  @Test("should replace what an earlier signature or a caller left, so signing again is signing once")
  func replacesEarlierSignatures() throws {
    let stale = try Self.signer(sessionToken: "OLDTOKEN").sign(
      try Self.request("https://h.example/k", headers: ["Host": "evil.example", "Authorization": "Bearer t0k", "X-Amz-Date": "stale"]), at: .distantPast)
    let again = try Self.signer().sign(stale, at: Self.instant)

    #expect(again.allHTTPHeaderFields?.count == 3)
    #expect(again.value(forHTTPHeaderField: "Authorization") == (try Self.sign("https://h.example/k")).value(forHTTPHeaderField: "Authorization"))
    #expect(again.value(forHTTPHeaderField: "x-amz-security-token") == nil)
    #expect(again.value(forHTTPHeaderField: "Host") == nil)
  }

  @Test("should sign a session token and the request's own method")
  func signsSessionTokensAndMethods() throws {
    var head = try Self.request("https://h.example/k")
    head.httpMethod = "HEAD"
    let signer = try Self.signer(sessionToken: "SESSION")
    let signed = signer.sign(head, at: Self.instant)
    let authorization = try #require(signed.value(forHTTPHeaderField: "Authorization"))

    #expect(signed.httpMethod == "HEAD")
    #expect(signed.value(forHTTPHeaderField: "x-amz-security-token") == "SESSION")
    #expect(authorization.contains("SignedHeaders=host;x-amz-content-sha256;x-amz-date;x-amz-security-token,"))
    head.httpMethod = "GET"
    #expect(authorization != signer.sign(head, at: Self.instant).value(forHTTPHeaderField: "Authorization"))
  }

  @Test("should leave an address that is not UTF-8 unsigned rather than sign another")
  func leavesUndecodableAddressesUnsigned() throws {
    let signed = try Self.sign("https://h.example/%FF", headers: ["Authorization": "stale"])

    #expect(signed.url?.absoluteString == "https://h.example/%FF")
    #expect(signed.value(forHTTPHeaderField: "Authorization") == nil)
  }

  @Test("should refuse a region that could not be part of a signature", arguments: ["", "us east", "us-east-1/s3", "us-east-1\r\nX-Evil: 1"])
  func refusesRegions(region: String) {
    #expect(throws: S3ConfigurationError.invalidRegion) { try Self.signer(region: region) }
  }

  @Test("should never show its keys")
  func redactsKeys() throws {
    let signer = try Self.signer(sessionToken: "SESSION")
    var dumped = ""
    dump(signer, to: &dumped)

    for text in [String(describing: signer), String(reflecting: signer), dumped] {
      for secret in [Self.keyID, Self.secret, "SESSION"] { #expect(!text.contains(secret)) }
    }
  }
}
