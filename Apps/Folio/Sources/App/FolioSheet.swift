import FolioCore
import Foundation
import SwiftUI

/// What the export sheet is asked for.
nonisolated enum ExportRequest: Hashable {
  case pages([PageID])
  case workspace
  /// A page on paper.
  case print(PageID)
}

/// Every sheet that more than one area asks for; an area shows its own small sheets itself.
nonisolated enum FolioSheet: Identifiable, Hashable {
  case newPage(PageContainer)
  /// Opens with one of the owner's templates chosen, when it is named.
  case templatePicker(TemplateTarget, chosen: TemplateID? = nil)
  case move([PageID])
  case tags(PageID)
  case rename(PageID)
  case icon(PageID)
  case saveAsTemplate(PageID)
  case importFiles([URL])
  case export(ExportRequest)
  case history(PageID)
  case conflicts(PageID)

  var id: Self { self }
}

/// Where what a template makes goes.
nonisolated enum TemplateTarget: Hashable {
  case newPage(PageContainer)
  /// A row where it was asked for in a view.
  case newRow(PageID, NewRowPlace)
  /// Into a page's blocks, after a block or, without one, at the end.
  case blocks(PageID, after: BlockID?)

  /// Where a new page goes; nil when blocks are made.
  var container: PageContainer? {
    switch self {
    case .newPage(let container): container
    case .newRow(let database, _): .database(database)
    case .blocks: nil
    }
  }
}

struct FolioSheetView: View {
  let sheet: FolioSheet

  var body: some View {
    switch sheet {
    case .newPage(let container): NewPageSheet(container: container)
    case .templatePicker(let target, let chosen): TemplatePickerSheet(target: target, chosen: chosen.map { .own($0) })
    case .move(let pages): MovePagesSheet(pages: pages)
    case .tags(let page): PageTagsSheet(page: page)
    case .rename(let page): RenamePageSheet(page: page)
    case .icon(let page): IconSheet(owner: .page(page))
    case .saveAsTemplate(let page): SaveAsTemplateSheet(page: page)
    case .importFiles(let files): ImportSheet(files: files)
    case .export(let scope): ExportSheet(scope: scope)
    case .history(let page): HistorySheet(page: page)
    case .conflicts(let page): PageConflictsSheet(page: page)
    }
  }
}
