import FolioCore
import Foundation
import UniformTypeIdentifiers

/// A page dragged out of the sidebar or a list. Inside the library it moves the page; a page's body takes the block beside it, which links the page.
@MainActor
enum PageDrag {
  /// Declared in the app's Info.plist.
  nonisolated static let type = UTType(exportedAs: "com.shadow.apps.folio.page")

  /// What the last drag began with. A drop target has to answer at once, long before the dragged data is there to be read.
  private(set) static var pages: [PageID] = []

  static func begin(_ page: PageSummary) -> NSItemProvider {
    pages = [page.id]
    let provider = NSItemProvider()
    provider.suggestedName = PageWords.title(page)
    let name = Data(page.id.text.utf8)
    var link = Block(.pageLink)
    link.attributes.page = page.id
    register(name, as: type, in: provider)
    register(BlockClipboard.data([BlockBranch(link)]), as: UTType(exportedAs: BlockClipboard.format), in: provider)
    return provider
  }

  nonisolated private static func register(_ data: Data, as type: UTType, in provider: NSItemProvider) {
    provider.registerDataRepresentation(for: type, visibility: .ownProcess) { completion in
      completion(data, nil)
      return nil
    }
  }
}
