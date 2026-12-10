public enum S3ErrorKind: Sendable, Equatable {
  case invalidKey
  case signatureMismatch
  case accessDenied
  case wrongRegion
  case clockSkew
  case rateLimited
  case noSuchKey
  case noSuchBucket
  case other
}
