import Foundation

/// Finds what an address in one of the files means among all of them. Addresses are only looked up here and never opened.
struct LinkIndex: Sendable {
  enum Target: Hashable, Sendable {
    case node(Int)
    case file(Int)
  }

  private struct Named: Sendable {
    /// In one letter case.
    let path: String
    let target: Target

    /// Whether it is nearer to the root.
    func precedes(_ other: Named) -> Bool { (ImportPath.depth(of: path), path) < (ImportPath.depth(of: other.path), other.path) }
  }

  /// All files of one name.
  private struct Namesakes: Sendable {
    /// By the name of the folder each is in.
    var near: [String: [Named]] = [:]
    var byFolder: [String: Target] = [:]
    var first: Named?

    mutating func add(_ named: Named) {
      let folder = ImportPath.folder(of: named.path)
      near[ImportPath.name(of: folder), default: []].append(named)
      if byFolder[folder] == nil { byFolder[folder] = named.target }
      if first.map(named.precedes) ?? true { first = named }
    }
  }

  private let base: String
  private let isNotion: Bool
  private var paths: [String: Target] = [:]
  /// The same in one letter case, for links written on a system that does not tell them apart.
  private var folded: [String: Target] = [:]
  private var ids: [String: Int] = [:]
  /// By the name alone, with its extension and for a page without, as notes link to one another.
  private var names: [String: Namesakes] = [:]

  init(base: String, isNotion: Bool) {
    self.base = base
    self.isNotion = isNotion
  }

  /// `isPage` lets the name be written without its extension; a folder is found by its path alone.
  mutating func add(_ target: Target, at path: String, isPage: Bool = false, isFolder: Bool = false) {
    if paths[path] == nil { paths[path] = target }
    let key = TextFolding.caseFolded(path)
    if folded[key] == nil { folded[key] = target }
    guard !isNotion, !isFolder else { return }
    let name = TextFolding.caseFolded(ImportPath.name(of: path))
    names[name, default: Namesakes()].add(Named(path: key, target: target))
    let stem = FileType.stem(of: name)
    if isPage, stem != name { names[stem, default: Namesakes()].add(Named(path: FileType.stem(of: key), target: target)) }
  }

  /// Lets links that name where a file was before find it, unless there is another one now.
  mutating func add(_ before: String, for path: String) { if let target = paths[path] { add(target, at: before, isFolder: true) } }

  mutating func add(_ node: Int, id: String) { if ids[id] == nil { ids[id] = node } }

  func callAsFunction(_ address: String, from folder: String) -> (target: Target, fragment: String?)? {
    if let id = NotionName.id(inAddress: address) { return ids[id].map { (.node($0), nil) } }
    if let (path, fragment) = MarkupAddress.relative(address), !path.isEmpty {
      if let target = place(path, from: folder) { return (target, fragment) }
      // A name with a percent sign that is no code.
      if path.contains("%") == false, address.contains("%"), let target = place(address, from: folder) { return (target, nil) }
    }
    return isNotion ? nil : note(address, from: folder)
  }

  private func place(_ path: String, from folder: String) -> Target? {
    let path = ImportPath.composed(path)
    let places = [ImportPath.isAbsolute(path) ? ImportPath.joined(base, path) : path, ImportPath.joined(base, path)]
    for (place, start) in zip(places, [ImportPath.isAbsolute(path) ? "" : folder, ""]) {
      guard let found = ImportPath.resolved(place, from: start), !found.isEmpty else { continue }
      if let target = paths[found] ?? folded[TextFolding.caseFolded(found)] { return target }
    }
    guard isNotion else { return nil }
    return NotionName(FileType.stem(of: ImportPath.name(of: path))).id.flatMap { ids[$0] }.map { .node($0) }
  }

  /// A name alone, or with the last folders before it: the one nearest to the page, else the one nearest to the root.
  private func note(_ address: String, from folder: String) -> (target: Target, fragment: String?)? {
    guard !address.contains("://"), !address.hasPrefix("mailto:"), address.utf8.count <= 1024 else { return nil }
    let whole = ImportPath.composed(address)
    let cut = whole.firstIndex(of: "#")
    let here = TextFolding.caseFolded(folder)
    for (name, fragment) in [(whole, nil), (cut.map { String(whole[..<$0]) } ?? "", cut.map { String(whole[whole.index(after: $0)...]) })] {
      let key = TextFolding.caseFolded(name.trimmingCharacters(in: .whitespaces))
      guard !key.isEmpty, let named = names[ImportPath.name(of: key)] else { continue }
      let nearest: Target?
      if ImportPath.depth(of: key) > 0 {
        let found = (named.near[ImportPath.name(of: ImportPath.folder(of: key))] ?? []).filter {
          $0.path == key || $0.path.utf8.suffix(key.utf8.count + 1).elementsEqual(("/" + key).utf8)
        }
        nearest = (found.first { ImportPath.folder(of: $0.path) == here } ?? found.min { $0.precedes($1) })?.target
      } else {
        nearest = named.byFolder[here] ?? named.first?.target
      }
      if let nearest { return (nearest, fragment) }
    }
    return nil
  }
}
