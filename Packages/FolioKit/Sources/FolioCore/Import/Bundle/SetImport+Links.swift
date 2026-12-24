import Foundation

extension SetImport {
  /// An address that leads nowhere is left as words, since nothing could open it. The reader has put a file a text names after the text already.
  mutating func dropDeadLinks() {
    if record == nil {
      for node in nodes.indices {
        for (property, value) in nodes[node].cells {
          if case .text(let text) = value, let text = text.withoutAddresses(where: { Self.isLocal($0, in: "", nil, isUnchanged: false) }) {
            nodes[node].cells[property] = .text(text)
          }
        }
      }
    }
    for node in nodes.indices {
      guard let file = nodes[node].file.map({ set.files[$0] }) else { continue }
      let isUnchanged = nodes[node].content.isUnchanged
      if let branches = nodes[node].content.branches.withoutAddresses(where: { Self.isLocal($0, in: file.folder, record, isUnchanged: isUnchanged) }) {
        nodes[node].content.branches = branches
      }
    }
  }

  /// Whether an address is one among the files or on the disk they come from. The app's own export keeps what was such an address in the workspace already.
  static func isLocal(_ address: String, in folder: String, _ record: ExportRecord?, isUnchanged: Bool) -> Bool {
    // What looks like a scheme of one letter is a drive.
    if let scheme = MarkupAddress.scheme(of: address) { return record == nil && (scheme == "file" || scheme.utf8.count == 1) }
    if address.hasPrefix("//") { return false }
    return record.map { !isUnchanged || $0.names(address, from: folder) } ?? true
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
