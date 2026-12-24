import Foundation
import ShadowCore
import Synchronization

/// Ids for places in pages that are named before the pages are read: `Page.md#a-heading` finds its block once every page is there.
final class ImportAnchors: Sendable {
  struct Place: Hashable, Sendable {
    let node: Int
    let name: String
  }

  private struct State {
    var ids: [Place: BlockID] = [:]
    var places: [BlockID: Place] = [:]
  }

  private let makeID: @Sendable () -> UUID
  private let state = Mutex(State())

  init(_ makeID: @escaping @Sendable () -> UUID) {
    self.makeID = makeID
  }

  func id(of place: Place) -> BlockID {
    state.withLock { state in
      if let id = state.ids[place] { return id }
      let id = BlockID(makeID())
      state.ids[place] = id
      state.places[id] = place
      return id
    }
  }

  var places: [BlockID: Place] { state.withLock { $0.places } }
}

/// Answers a reader's questions about the addresses in one file and keeps what it was asked, to tell afterwards what was not found.
struct LinkFollower: Sendable {
  private final class Log: Sendable {
    struct State {
      var order = [String]()
      /// Whether the address was one of a picture.
      var pictures: [String: Bool] = [:]
      var mentions = [Int]()
      var seen = Set<Int>()
      var last: String?
    }

    let state = Mutex(State())
  }

  let index: LinkIndex
  let pages: [PageID]
  let shelf: AttachmentShelf
  let anchors: ImportAnchors
  /// Where the links start from. A file that was moved has the ways it had before, unless the program that moved it wrote others.
  let folders: [String]
  let node: Int
  private let log = Log()

  init(_ index: LinkIndex, pages: [PageID], shelf: AttachmentShelf, anchors: ImportAnchors, folders: [String], node: Int) {
    self.index = index
    self.pages = pages
    self.shelf = shelf
    self.anchors = anchors
    self.folders = folders
    self.node = node
  }

  var resolver: MarkupResolver { MarkupResolver(target: { target($0) }, file: { file($0) }) }

  private func find(_ address: String) -> (target: LinkIndex.Target, fragment: String?)? { folders.lazy.compactMap { index(address, from: $0) }.first }

  private func target(_ address: String) -> InlineTarget? {
    note(address, asPicture: false)
    if address.hasPrefix("#") {
      let name = String(address.dropFirst())
      return name.isEmpty ? nil : .block(pages[node], anchors.id(of: ImportAnchors.Place(node: node, name: name.removingPercentEncoding ?? name)))
    }
    guard let (found, fragment) = find(address), case .node(let page) = found else { return nil }
    log.state.withLock { state in if state.seen.insert(page).inserted { state.mentions.append(page) } }
    guard let fragment, !fragment.isEmpty else { return .page(pages[page]) }
    return .block(pages[page], anchors.id(of: ImportAnchors.Place(node: page, name: fragment)))
  }

  private func file(_ address: String) -> FileReference? {
    note(address, asPicture: true)
    if let picture = embedded(address) { return picture }
    guard let (found, _) = find(address), case .file(let file) = found else { return nil }
    return shelf[file]
  }

  /// A picture that is part of the text.
  private func embedded(_ address: String) -> FileReference? { MarkupAddress.scheme(of: address) == "data" ? shelf.picture(address) : nil }

  /// A link is asked for as a page first; a picture only as a file.
  private func note(_ address: String, asPicture: Bool) {
    log.state.withLock { state in
      if asPicture, state.last == address { return }
      if !asPicture { state.last = address }
      if state.pictures[address] == nil { state.order.append(address) }
      state.pictures[address] = asPicture || state.pictures[address] ?? false
    }
  }

  /// The pages the file names, in the order of the text.
  var mentions: [Int] { log.state.withLock { $0.mentions } }

  func noteMissing(of path: String, in notes: inout ImportNotes, isLocal: (String) -> Bool) {
    let (order, pictures) = log.state.withLock { ($0.order, $0.pictures) }
    for address in order {
      let isPicture = pictures[address] ?? false
      if MarkupAddress.isWeb(address) || address.hasPrefix("//") {
        if isPicture { notes.add(.remotePicture, path, address) }
        continue
      }
      guard isPicture || isLocal(address), !address.hasPrefix("#"), !address.isEmpty, find(address) == nil, embedded(address) == nil else { continue }
      notes.add(isPicture || Self.namesFile(address) ? .attachmentMissing : .linkTargetMissing, path, MarkupAddress.isAllowed(address) ? address : String(address.prefix(40)))
    }
  }

  private static func namesFile(_ address: String) -> Bool {
    let path = MarkupAddress.relative(address)?.path ?? address
    guard let kind = FileKind(name: ImportPath.name(of: path)) else { return false }
    return kind.isAttachment
  }
}
