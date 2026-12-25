import Foundation

/// File names made from titles, which any system takes and which no unpacker reads as a way out of its folder.
public enum ArchiveName {
  /// Below the 255 bytes a file system allows, so that a few folders deep still fit in one archive path.
  public static let maximumBytes = 160
  private static let diskBytes = 255
  private static let longestEnding = 32

  private static let reserved: Set<String> = Set(["con", "prn", "aux", "nul"] + (1...9).flatMap { ["com\($0)", "lpt\($0)"] })
  /// What systems leave beside other files, which programs that read an archive pass over.
  private static let systemNames: Set<String> = ["thumbs.db", "desktop.ini", "__macosx"]

  /// The title as a file name with an extension, `fallback` when nothing of the title can be kept.
  public static func file(_ title: String, extension suffix: String = "", fallback: String = "Untitled") -> String {
    let ending = suffix.isEmpty ? "" : "." + suffix
    let name = stem(title, fallback: fallback, bytes: maximumBytes - ending.utf8.count) + ending
    return systemNames.contains(name.lowercased()) ? "_" + name : name
  }

  /// A name a file came with, changed only where a disk would refuse it, or would hide the file.
  public static func local(_ given: String, fallback: String) -> String {
    var scalars = String.UnicodeScalarView()
    for scalar in given.unicodeScalars {
      switch scalar {
      case "/", ":": scalars.append("-")
      default: scalars.append(isRefused(scalar) ? " " : scalar)
      }
    }
    if scalars.first == nil || scalars.first == "." { scalars.insert(contentsOf: fallback.unicodeScalars, at: scalars.startIndex) }
    let name = String(scalars)
    guard name.utf8.count > diskBytes else { return name }
    let ending = name.lastIndex(of: ".").map { String(name[$0...]) }.flatMap { $0.utf8.count <= longestEnding ? $0 : nil } ?? ""
    let stem = cut(String(name.dropLast(ending.count)), to: diskBytes - ending.utf8.count)
    return (stem.isEmpty ? fallback : stem) + ending
  }

  static func stem(_ title: String, fallback: String, bytes: Int) -> String {
    var stem = cut(tidied(title), to: bytes)
    if stem.isEmpty { stem = cut(tidied(fallback), to: bytes) }
    let device = stem.prefix { $0 != "." }.trimmingCharacters(in: .whitespaces).lowercased()
    return reserved.contains(device) ? cut("_" + stem, to: bytes) : stem
  }

  /// Whether an archive's path stays inside the folder it is unpacked into. A folder's own entry ends in a slash.
  static func isSafePath(_ path: String) -> Bool {
    guard !path.isEmpty, !path.unicodeScalars.contains(where: { $0 == "\\" || $0.properties.generalCategory == .control }) else { return false }
    var parts = path.split(separator: "/", omittingEmptySubsequences: false)
    if parts.count > 1, parts.last?.isEmpty == true { parts.removeLast() }
    // A drive's letter makes a path of its own on Windows.
    guard path.dropFirst().first != ":" else { return false }
    return parts.allSatisfy { !$0.isEmpty && $0 != "." && $0 != ".." }
  }

  private static func tidied(_ title: String) -> String {
    var scalars = String.UnicodeScalarView()
    for scalar in title.precomposedStringWithCanonicalMapping.unicodeScalars {
      switch scalar {
      case "/", "\\", ":", "|": scalars.append("-")
      case "*", "?", "\"", "<", ">": scalars.append(" ")
      default: scalars.append(isUnwanted(scalar) || scalar.properties.isWhitespace ? " " : scalar)
      }
    }
    return String(trimmed(String(scalars).split(separator: " ").joined(separator: " ")[...]))
  }

  /// Windows drops a name's trailing dots and spaces, and a leading dot hides the file everywhere else.
  private static func trimmed(_ name: Substring) -> Substring {
    var name = name.drop { $0 == "." || $0 == " " }
    while name.last == "." || name.last == " " { name.removeLast() }
    return name
  }

  private static func cut(_ name: String, to bytes: Int) -> String {
    guard name.utf8.count > bytes else { return name }
    var end = name.startIndex
    var count = 0
    for index in name.indices {
      count += name[index].utf8.count
      guard count <= bytes else { break }
      end = name.index(after: index)
    }
    return String(trimmed(name[..<end]))
  }

  /// Joiners stay, since scripts and emoji are spelled with them; what turns text around or is invisible goes.
  private static func isUnwanted(_ scalar: Unicode.Scalar) -> Bool {
    switch scalar.properties.generalCategory {
    case .lineSeparator, .paragraphSeparator: true
    case .format: scalar != "\u{200C}" && scalar != "\u{200D}" && !(0xE0020...0xE007F).contains(scalar.value)
    default: isRefused(scalar)
    }
  }

  /// Apple's file system makes no file whose name has a code point without a character.
  private static func isRefused(_ scalar: Unicode.Scalar) -> Bool {
    switch scalar.properties.generalCategory {
    case .control, .unassigned: true
    default: false
    }
  }
}

/// Names that differ within each folder even where case and accents' spelling do not count, as on a Mac or on Windows.
struct ArchiveNames {
  private var taken: [String: Set<String>] = [:]
  private var next: [String: Int] = [:]

  mutating func unique(_ title: String, extension suffix: String = "", fallback: String = "Untitled", in folder: String = "") -> String {
    let ending = suffix.isEmpty ? "" : "." + suffix
    let plain = ArchiveName.file(title, extension: suffix, fallback: fallback)
    let counter = folder + "/" + Self.folded(plain)
    var name = plain
    var number = next[counter] ?? 1
    while taken[folder]?.contains(Self.folded(name)) ?? false {
      number += 1
      let mark = " \(number)"
      name = ArchiveName.stem(title, fallback: fallback, bytes: ArchiveName.maximumBytes - ending.utf8.count - mark.utf8.count) + mark + ending
    }
    next[counter] = number
    taken[folder, default: []].insert(Self.folded(name))
    return name
  }

  private static func folded(_ name: String) -> String { name.precomposedStringWithCanonicalMapping.lowercased() }
}
