import ShadowCore

public enum MarkdownError: ShadowError, Equatable {
  case tooLarge(bytes: Int, limit: Int)
  case notUTF8

  public var code: String {
    switch self {
    case .tooLarge: "markdown.too_large"
    case .notUTF8: "markdown.not_utf8"
    }
  }

  public var errorDescription: String? {
    switch self {
    case .tooLarge(let bytes, let limit): "The chapter is \(bytes) bytes, over the \(limit)-byte limit."
    case .notUTF8: "The chapter is not valid UTF-8 text."
    }
  }
}
