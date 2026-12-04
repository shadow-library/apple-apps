import Foundation

struct Entry {
  let catalog: String
  let value: String
}

let britishSpellings =
  #"\b(?:cancell(?:ed|ing)|categoris(?:e|ed|es|ing)|uncategorised|organis(?:e|ed|es|ing|ation)|summaris(?:e|ed|es|ing)|finalis(?:e|ed|es|ing)|"#
  + #"recognis(?:e|ed|es|ing)|authoris(?:e|ed|es|ing|ation)|synchronis(?:e|ed|es|ing|ation)|customis(?:e|ed|es|ing|ation)|analys(?:e|ed|ing)|"#
  + #"catalogue[sd]?|colour(?:s|ed|ful)?|favourites?|behaviours?|licences?|centre[sd]?|towards|travell(?:ed|ing|er)|labell(?:ed|ing)|"#
  + #"modell(?:ed|ing)|neighbours?|honours?|judgement|whilst|amongst|grey)\b"#

let catalogRoots = ["Apps", "Packages"]
let shellCatalogs = "Packages/ShadowKit/Sources/ShadowAppShell/Resources/"

func values(in node: Any) -> [String] {
  guard let object = node as? [String: Any] else { return [] }
  return object.flatMap { key, child -> [String] in
    if key == "stringUnit", let value = (child as? [String: Any])?["value"] as? String { return [value] }
    return values(in: child)
  }
}

func catalogs(under root: URL) -> [String] {
  catalogRoots.flatMap { directory -> [String] in
    let enumerator = FileManager.default.enumerator(at: root.appending(path: directory), includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
    return (enumerator?.allObjects as? [URL] ?? []).filter { $0.pathExtension == "xcstrings" }.map { String($0.standardizedFileURL.path.dropFirst(root.path.count + 1)) }
  }
  .sorted()
}

func entries(of catalog: String, under root: URL) throws -> [Entry] {
  let data = try Data(contentsOf: root.appending(path: catalog))
  let strings = (try JSONSerialization.jsonObject(with: data) as? [String: Any])?["strings"] as? [String: Any] ?? [:]
  return strings.flatMap { key, entry -> [Entry] in
    let localized = values(in: entry)
    return (localized.isEmpty ? [key] : localized).map { Entry(catalog: catalog, value: $0) }
  }
}

func problems(in all: [Entry]) -> [String] {
  var found: [String] = []
  for entry in all {
    let report = { (rule: String) in found.append("\(entry.catalog): \(rule): \(entry.value)") }
    if entry.value.contains("'") { report("straight apostrophe, use ’") }
    if entry.value.range(of: britishSpellings, options: [.regularExpression, .caseInsensitive]) != nil { report("British spelling, use American") }
    if entry.catalog.hasPrefix(shellCatalogs), entry.value.range(of: #"\bvaults?\b"#, options: [.regularExpression, .caseInsensitive]) != nil {
      report("the shell never names the vault word, use %@")
    }
  }
  let capitalised = all.filter { $0.value.first?.isUppercase == true }
  for (_, group) in Dictionary(grouping: capitalised, by: { $0.value.lowercased() }) {
    let spellings = Set(group.map(\.value)).sorted()
    guard spellings.count > 1 else { continue }
    let places = Set(group.map { "\($0.catalog) “\($0.value)”" }).sorted().joined(separator: ", ")
    found.append("labels differing only in capitalisation: \(places)")
  }
  return found.sorted()
}

let root = URL(filePath: FileManager.default.currentDirectoryPath).standardizedFileURL
do {
  let paths = catalogs(under: root)
  guard !paths.isEmpty else {
    FileHandle.standardError.write(Data("check-copy: no string catalogs under \(root.path); run it from the repository root\n".utf8))
    exit(1)
  }
  let found = problems(in: try paths.flatMap { try entries(of: $0, under: root) })
  guard found.isEmpty else {
    FileHandle.standardError.write(Data((found.map { "error: \($0)" } + [""]).joined(separator: "\n").utf8))
    exit(1)
  }
  print("copy: \(paths.count) catalogs checked")
} catch {
  FileHandle.standardError.write(Data("check-copy: \(error)\n".utf8))
  exit(1)
}
