import Foundation
import ShadowSync

extension SetImport {
  private struct Group: Hashable {
    /// The page the files go to the end of.
    var page: Int?
    /// Else the folder or page a new page is made in, and that page's title.
    var holder: Int?
    var title = ""
  }

  /// Files that nothing shows still come along: with the page whose folder they are in, or together in a page of their own.
  mutating func collectFiles() throws {
    let named = namedFiles
    var groups = [Group: [FileReference]]()
    var order = [Group]()
    for (file, entry) in set.files.enumerated() {
      guard let reference = shelf[file], !named.contains(reference.blob), entry.kind.isAttachment || entry.kind == .support else { continue }
      guard entry.kind != .support else {
        notes.add(.skippedFile, entry.path)
        continue
      }
      let group = group(of: entry.folder)
      if groups[group] == nil { order.append(group) }
      groups[group, default: []].append(reference)
    }
    for group in order {
      let files = groups[group] ?? []
      let blocks = blocks(showing: files)
      if let page = group.page {
        nodes[page].content.branches += blocks
        continue
      }
      let isAlone = set.name.isEmpty && files.count == 1
      let title =
        !group.title.isEmpty
        ? group.title
        : isAlone ? FileType.stem(of: files[0].name) : files.allSatisfy { FileType.isImage($0.type) } ? options.words.pictures : options.words.files
      var node = ImportNode(id: moment.newID(), variant: .page, parent: group.holder, name: title, folder: "")
      node.content.title = title
      node.content.branches = blocks
      _ = try add(node)
    }
  }

  func blocks(showing files: [FileReference]) -> [BlockBranch] {
    files.map { file in
      var attributes = BlockAttributes()
      attributes.file = file
      return BlockBranch(Block(id: moment.newID(), FileType.isImage(file.type) ? .image : .file, attributes: attributes))
    }
  }

  /// Every attachment a page shows, holds as a value, or has as its icon, its cover or the icon of a view.
  private var namedFiles: Set<BlobID> {
    var named = Set<BlobID>()
    func add(_ icon: PageIcon?) { if case .image(let blob) = icon { named.insert(blob) } }
    func add(_ branches: [BlockBranch]) {
      for branch in branches {
        if let file = branch.block.attributes.file { named.insert(file.blob) }
        add(branch.block.attributes.icon)
        add(branch.children)
      }
    }
    for node in nodes {
      for icon in [node.content.icon] + (node.database?.views ?? []).map(\.options.icon) { add(icon) }
      if case .image(let file, _) = node.content.cover { named.insert(file.blob) }
      add(node.content.branches)
      for value in node.cells.values { if case .files(let files) = value { named.formUnion(files.map(\.blob)) } }
    }
    return named
  }

  private func group(of folder: String) -> Group {
    var (folder, title) = (folder, "")
    while !folder.isEmpty, owners[folder] == nil {
      if title.isEmpty { title = ImportPath.name(of: folder) }
      folder = ImportPath.folder(of: folder)
    }
    guard let holder = owners[folder]?.first else { return Group(title: isNotion ? NotionName(title).title : title) }
    return switch nodes[holder].variant {
    case .page: Group(page: holder)
    case .folder: Group(holder: holder, title: title)
    // A row belongs into the table, a page of files does not.
    case .database: Group(holder: nodes[holder].parent, title: title)
    }
  }
}
