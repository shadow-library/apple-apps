import Foundation
import ShadowSyncS3
import Testing

@Suite("S3ErrorKind", TestTimeLimit.quick)
struct S3ErrorKindTests {
  private static func kind(_ status: Int, code: String?, headers: [String: String] = [:]) -> S3ErrorKind {
    let body = code.map { "<?xml version=\"1.0\" encoding=\"UTF-8\"?><Error><Code>\($0)</Code><Message>text</Message></Error>" } ?? ""
    return S3ErrorKind(status: status, headers: headers, body: Data(body.utf8))
  }

  @Test("should name each error code the catalog tells apart")
  func namesCodes() {
    let cases: [(Int, String, S3ErrorKind)] = [
      (403, "InvalidAccessKeyId", .invalidKey), (403, "ExpiredToken", .invalidKey), (400, "InvalidToken", .invalidKey),
      (401, "Unauthorized", .invalidKey), (403, "InvalidSecurity", .invalidKey), (400, "InvalidAuthentication", .invalidKey), (401, "InvalidAuthentication", .invalidKey),
      (403, "SignatureDoesNotMatch", .signatureMismatch), (403, "AccessDenied", .accessDenied), (403, "AllAccessDisabled", .accessDenied),
      (301, "PermanentRedirect", .wrongRegion), (400, "AuthorizationHeaderMalformed", .wrongRegion), (403, "RequestTimeTooSkewed", .clockSkew),
      (503, "SlowDown", .rateLimited), (404, "NoSuchKey", .noSuchKey), (404, "NoSuchBucket", .noSuchBucket), (400, "InvalidArgument", .other),
    ]
    for (status, code, kind) in cases { #expect(Self.kind(status, code: code) == kind, "\(code)") }
  }

  @Test("should read a wrong-region redirect from its header when there is no body, and nothing else")
  func readsRegionHeader() {
    #expect(Self.kind(301, code: nil, headers: ["x-amz-bucket-region": "eu-west-1"]) == .wrongRegion)
    #expect(Self.kind(403, code: nil, headers: ["x-amz-bucket-region": "eu-west-1"]) == .other)
    #expect(Self.kind(301, code: nil) == .other)
  }

  @Test("should give no kind to a body that is not an S3 error")
  func ignoresOtherBodies() {
    for body in ["", "<html><body>Forbidden</body></html>", "<Error><Code>SignatureDoesNotMatch", "not xml at all", "<Error><Code></Code></Error>"] {
      #expect(S3ErrorKind(status: 403, headers: [:], body: Data(body.utf8)) == .other, "\(body)")
    }
  }
}
