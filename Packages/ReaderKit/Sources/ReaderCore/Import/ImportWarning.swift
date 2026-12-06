public enum ImportWarning: Sendable, Equatable {
  case usesNumberIdentity
  case unverifiedChapters(count: Int)
  case missingImage(file: String)
  case unsupportedImage(file: String)
  case imageTooLarge(file: String)
}
