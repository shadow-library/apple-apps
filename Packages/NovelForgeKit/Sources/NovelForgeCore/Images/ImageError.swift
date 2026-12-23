import Foundation
import ShadowCore
import ShadowStore
import ShadowSync

public enum ImageError: ShadowError, Equatable {
  case novelNotFound(UUID)
  case entityNotFound(String)
  case chapterOutOfRange(Int)
  case unsupportedFormat
  case tooLarge(bytes: Int, limit: Int)
  case blob(BlobError)
  case store(StoreError)

  public var code: String {
    switch self {
    case .novelNotFound: "image.novel_not_found"
    case .entityNotFound: "image.entity_not_found"
    case .chapterOutOfRange: "image.chapter_out_of_range"
    case .unsupportedFormat: "image.unsupported_format"
    case .tooLarge: "image.too_large"
    case .blob(let error): error.code
    case .store(let error): error.code
    }
  }

  public var errorDescription: String? {
    switch self {
    case .novelNotFound(let novel): "Project \(novel.uuidString) not found"
    case .entityNotFound(let entity): "Story bible entry \(entity) not found"
    case .chapterOutOfRange(let chapter): "\(chapter) is not a chapter number"
    case .unsupportedFormat: "The file is not a PNG, JPEG, WebP, GIF or HEIC image"
    case .tooLarge(let bytes, let limit): "The image is \(bytes) bytes; images are at most \(limit) bytes"
    case .blob(let error): error.errorDescription
    case .store(let error): error.errorDescription
    }
  }

  public static func == (left: ImageError, right: ImageError) -> Bool {
    left.code == right.code && left.errorDescription == right.errorDescription
  }
}
