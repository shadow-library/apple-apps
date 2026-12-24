import CoreGraphics
import FolioCore
import SwiftUI

/// A symbol in one color. Only SwiftUI draws them, on the main actor, so all that a document needs are drawn before it is.
nonisolated struct PrintSymbol: Hashable, Sendable {
  let name: String
  let ink: PrintInk

  static func used(in sheets: [[SheetMark]]) -> Set<PrintSymbol> {
    var symbols: Set<PrintSymbol> = []
    for mark in sheets.joined() { if case .symbol(let name, let ink) = mark.shape { symbols.insert(PrintSymbol(name: name, ink: ink)) } }
    return symbols
  }

  @MainActor
  static func drawn(_ symbols: Set<PrintSymbol>) -> [PrintSymbol: CGImage] {
    var images: [PrintSymbol: CGImage] = [:]
    for symbol in symbols {
      let renderer = ImageRenderer(
        content: Image(systemName: symbol.name).resizable().scaledToFit().foregroundStyle(Color(cgColor: symbol.ink.color)).frame(width: 32, height: 32))
      renderer.scale = 5
      images[symbol] = renderer.cgImage
    }
    return images
  }
}
