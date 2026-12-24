import Foundation

extension SetImport {
  /// An address that leads nowhere is left as words, since nothing could open it. The reader has put a file a text names after the text already.
  mutating func dropDeadLinks() {
    if record == nil {
      for node in nodes.indices {
        for (property, value) in nodes[node].cells {
          if case .text(let text) = value, let text = text.withoutAddresses(where: { Self.isLocal($0, in: [""], nil, isUnchanged: false) }) {
            nodes[node].cells[property] = .text(text)
          }
        }
      }
    }
    for node in nodes.indices {
      guard let file = nodes[node].file.map({ set.files[$0] }) else { continue }
      let isUnchanged = nodes[node].content.isUnchanged
      let folders = [file.folder, record?.before[file.path].map(ImportPath.folder(of:))].compactMap(\.self)
      let own = Self.addresses(in: nodes[node].item.flatMap { record?.items[$0].blocks } ?? [])
      if let branches = nodes[node].content.branches.withoutAddresses(where: { Self.isLocal($0, in: folders, record, isUnchanged: isUnchanged, own) }) {
        nodes[node].content.branches = branches
      }
    }
  }

  /// Whether an address is one among the files or on the disk they come from. The app's own export keeps what was such an address in the workspace already, which `own` holds
  /// where the record tells.
  static func isLocal(_ address: String, in folders: [String], _ record: ExportRecord?, isUnchanged: Bool, _ own: Set<String> = []) -> Bool {
    // What looks like a scheme of one letter is a drive.
    if let scheme = MarkupAddress.scheme(of: address) { return record == nil && (scheme == "file" || scheme.utf8.count == 1) }
    if address.hasPrefix("//") || own.contains(address) { return false }
    return record.map { record in !isUnchanged || folders.contains { record.names(address, from: $0) } } ?? true
  }

  /// The addresses the blocks lead to that have no scheme.
  static func addresses(in branches: [BlockBranch]) -> Set<String> {
    var found = Set<String>()
    branches.visit { block in
      for case .url(let address) in block.targets where MarkupAddress.scheme(of: address) == nil { found.insert(address) }
    }
    return found
  }
}

extension [BlockBranch] {
  /// Nil when there is none, as in most pages.
  fileprivate func withoutAddresses(where isLocal: (String) -> Bool) -> [BlockBranch]? {
    var hasChanged = false
    let branches = map { branch in
      var (block, children) = (branch.block, branch.children)
      if let text = block.text.withoutAddresses(where: isLocal) {
        block.text = text
        hasChanged = true
      }
      if !block.attributes.isEmpty {
        if let caption = block.attributes.caption.withoutAddresses(where: isLocal) {
          block.attributes.caption = caption
          hasChanged = true
        }
        for (column, text) in block.attributes.cells {
          guard let text = text.withoutAddresses(where: isLocal) else { continue }
          block.attributes.cells[column] = text
          hasChanged = true
        }
      }
      if let inner = children.withoutAddresses(where: isLocal) {
        children = inner
        hasChanged = true
      }
      return BlockBranch(block, children)
    }
    return hasChanged ? branches : nil
  }
}

extension RichText {
  fileprivate func withoutAddresses(where isLocal: (String) -> Bool) -> RichText? {
    func isDead(_ target: InlineTarget?) -> Bool {
      guard case .url(let address) = target else { return false }
      return isLocal(address)
    }
    return spans.contains { isDead($0.style.target) } ? mappingTargets { isDead($0) ? nil : $0 } : nil
  }
}
