import Foundation
import NovelForgeCore
import ShadowAppShell

enum ImageErrors {
  static func presented(_ error: ImageError) -> PresentedError {
    if case .store(let store) = error { return PresentedError(store) }
    return PresentedError(headline: headline(code: error.code) ?? generic, detail: error.code)
  }

  static func presented(_ error: ImageEncoderError) -> PresentedError {
    switch error {
    case .unreadable: PresentedError(headline: String(localized: "That file isn’t an image Novel Forge can read.", table: "Images"), detail: "image.unreadable")
    case .tooLarge: PresentedError(headline: String(localized: "That image is too large even after shrinking it.", table: "Images"), detail: "image.too_large")
    }
  }

  static func headline(code: String) -> String? {
    switch code {
    case "image.novel_not_found": String(localized: "This novel isn’t there any more.", table: "Images")
    case "image.entity_not_found": String(localized: "This story bible entry isn’t there any more.", table: "Images")
    case "image.chapter_out_of_range": String(localized: "Pick a chapter from 1 up.", table: "Images")
    case "image.unsupported_format": String(localized: "Pick a PNG, JPEG, WebP, GIF or HEIC image.", table: "Images")
    case "image.too_large": String(localized: "That image is too large even after shrinking it.", table: "Images")
    default: nil
    }
  }

  static var generic: String { String(localized: "Something went wrong.", table: "Images") }
}
