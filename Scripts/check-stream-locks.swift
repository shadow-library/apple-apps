import Foundation

let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let defaultRoots = ["Apps", "Packages", "Scripts", "Tuist"]
let skippedDirectories: Set<String> = ["Derived", "node_modules"]
let lockCalls: Set<String> = ["withLock", "withLockUnchecked", "withLockIfAvailable"]
let allowMarker = Array("yield-under-lock:".utf8)
let continuationNames = ["yield", "finish"].map { ($0, Array($0.utf8)) }
let throwingLabel = Array("throwing".utf8)
let declarationKeywords: Set<String> = ["func", "var", "let", "case", "init", "deinit", "subscript", "struct", "class", "enum", "extension", "protocol"]

struct Hit: Comparable {
  let path: String
  let line: Int
  let call: String
  let lockLine: Int

  var description: String {
    "\(path):\(line): error: \(call) inside the \(lockLine == line ? "" : "line \(lockLine) ")lock body; resume a continuation only after the lock is released"
  }

  static func < (lhs: Hit, rhs: Hit) -> Bool { (lhs.path, lhs.line) < (rhs.path, rhs.line) }
}

extension [UInt8] {
  func matches(_ bytes: [UInt8], at position: Int) -> Bool {
    guard position >= 0, position + bytes.count <= count else { return false }
    for offset in bytes.indices where self[position + offset] != bytes[offset] { return false }
    return true
  }
}

extension UInt8 {
  static let newline = UInt8(ascii: "\n")
  static let space = UInt8(ascii: " ")
  static let quote = UInt8(ascii: "\"")
  static let hash = UInt8(ascii: "#")
  static let slash = UInt8(ascii: "/")
  static let star = UInt8(ascii: "*")
  static let backslash = UInt8(ascii: "\\")
  static let openParen = UInt8(ascii: "(")
  static let closeParen = UInt8(ascii: ")")
  static let openBrace = UInt8(ascii: "{")
  static let closeBrace = UInt8(ascii: "}")

  var isIdentifier: Bool { (self >= 0x30 && self <= 0x39) || (self >= 0x41 && self <= 0x5A) || (self >= 0x61 && self <= 0x7A) || self == 0x5F || self >= 0x80 }
  var isWhitespace: Bool { self == .space || self == .newline || self == 0x09 || self == 0x0D }
}

/// Comments, strings and `#/…/#` regex literals blanked to spaces, newlines kept; a bare `/…/` regex literal is read as code.
struct Masked {
  private enum Context {
    case code(interpolationDepth: Int?)
    case string(hashes: Int, multiline: Bool)
  }

  var code: [UInt8]
  var allowedLines: Set<Int> = []

  init(_ source: [UInt8]) {
    code = source
    var contexts: [Context] = [.code(interpolationDepth: nil)]
    var index = 0
    var line = 1
    func blank(_ range: Range<Int>) {
      for position in range where position < source.count && source[position] != .newline { code[position] = .space }
    }
    func starts(_ bytes: [UInt8], at position: Int) -> Bool { source.matches(bytes, at: position) }
    func hashes(at position: Int) -> Int {
      var count = 0
      while position + count < source.count, source[position + count] == .hash { count += 1 }
      return count
    }
    func newlines(in range: Range<Int>) -> Int { source[range.clamped(to: 0..<source.count)].reduce(0) { $0 + ($1 == .newline ? 1 : 0) } }

    while index < source.count {
      let byte = source[index]
      switch contexts[contexts.count - 1] {
      case .code(let depth):
        if starts([.slash, .slash], at: index) {
          var end = index
          while end < source.count, source[end] != .newline { end += 1 }
          let comment = Array(source[index..<end])
          if let marker = comment.firstRange(of: allowMarker), comment[marker.upperBound...].contains(where: { !$0.isWhitespace }) { allowedLines.insert(line) }
          blank(index..<end)
          index = end
        } else if starts([.slash, .star], at: index) {
          var end = index + 2
          var nesting = 1
          while end < source.count, nesting > 0 {
            if starts([.slash, .star], at: end) {
              nesting += 1
              end += 2
            } else if starts([.star, .slash], at: end) {
              nesting -= 1
              end += 2
            } else {
              end += 1
            }
          }
          line += newlines(in: index..<end)
          blank(index..<end)
          index = end
        } else if byte == .quote || (byte == .hash && !(index > 0 && source[index - 1].isIdentifier)) {
          let count = hashes(at: index)
          let opener = index + count
          if opener < source.count, source[opener] == .quote {
            let multiline = starts([.quote, .quote, .quote], at: opener)
            let end = opener + (multiline ? 3 : 1)
            blank(index..<end)
            index = end
            contexts.append(.string(hashes: count, multiline: multiline))
          } else if count > 0, opener < source.count, source[opener] == .slash {
            var end = opener + 1
            while end < source.count, !(source[end] == .slash && hashes(at: end + 1) >= count) {
              end += source[end] == .backslash ? 2 : 1
            }
            end = min(source.count, end + 1 + count)
            line += newlines(in: index..<end)
            blank(index..<end)
            index = end
          } else {
            index = max(opener, index + 1)
          }
        } else {
          if byte == .newline { line += 1 }
          if let depth, byte == .openParen { contexts[contexts.count - 1] = .code(interpolationDepth: depth + 1) }
          if let depth, byte == .closeParen {
            if depth == 0 {
              blank(index..<index + 1)
              contexts.removeLast()
            } else {
              contexts[contexts.count - 1] = .code(interpolationDepth: depth - 1)
            }
          }
          index += 1
        }
      case .string(let count, let multiline):
        let closer: [UInt8] = (multiline ? [.quote, .quote, .quote] : [.quote]) + Array(repeating: .hash, count: count)
        if byte == .backslash, hashes(at: index + 1) >= count {
          let next = index + 1 + count
          if next < source.count, source[next] == .openParen {
            blank(index..<next + 1)
            index = next + 1
            contexts.append(.code(interpolationDepth: 0))
          } else {
            if next < source.count, source[next] == .newline { line += 1 }
            blank(index..<next + 1)
            index = next + 1
          }
        } else if starts(closer, at: index) {
          blank(index..<index + closer.count)
          index += closer.count
          contexts.removeLast()
        } else {
          if byte == .newline { line += 1 }
          blank(index..<index + 1)
          index += 1
        }
      }
    }
  }
}

func lineNumbers(of code: [UInt8]) -> [Int] {
  var lines = [Int](repeating: 1, count: code.count + 1)
  var line = 1
  for (position, byte) in code.enumerated() {
    lines[position] = line
    if byte == .newline { line += 1 }
  }
  lines[code.count] = line
  return lines
}

func word(before position: Int, in code: [UInt8]) -> String {
  var end = position
  while end > 0, code[end - 1].isWhitespace { end -= 1 }
  var start = end
  while start > 0, code[start - 1].isIdentifier { start -= 1 }
  return String(decoding: code[start..<end], as: UTF8.self)
}

func skipWhitespace(from position: Int, in code: [UInt8]) -> Int {
  var index = position
  while index < code.count, code[index].isWhitespace { index += 1 }
  return index
}

func matching(_ open: UInt8, _ close: UInt8, from position: Int, in code: [UInt8]) -> Int? {
  var depth = 0
  for index in position..<code.count {
    if code[index] == open { depth += 1 }
    if code[index] == close {
      depth -= 1
      if depth == 0 { return index }
    }
  }
  return nil
}

func lockBody(after nameEnd: Int, in code: [UInt8]) -> Range<Int>? {
  var index = skipWhitespace(from: nameEnd, in: code)
  if index < code.count, code[index] == .openParen {
    let inner = skipWhitespace(from: index + 1, in: code)
    if inner < code.count, code[inner] == .openBrace {
      index = inner
    } else {
      guard let close = matching(.openParen, .closeParen, from: index, in: code) else { return nil }
      index = skipWhitespace(from: close + 1, in: code)
    }
  }
  guard index < code.count, code[index] == .openBrace, let close = matching(.openBrace, .closeBrace, from: index, in: code) else { return nil }
  return index + 1..<close
}

func continuationCall(at position: Int, in code: [UInt8]) -> String? {
  guard position == 0 || !code[position - 1].isIdentifier else { return nil }
  for (name, bytes) in continuationNames {
    let end = position + bytes.count
    guard end < code.count, code.matches(bytes, at: position), !code[end].isIdentifier else { continue }
    let paren = skipWhitespace(from: end, in: code)
    guard paren < code.count, code[paren] == .openParen else { return nil }
    if name == "yield" { return "yield(…)" }
    let argument = skipWhitespace(from: paren + 1, in: code)
    if argument < code.count, code[argument] == .closeParen { return "finish()" }
    if code.matches(throwingLabel, at: argument) { return "finish(throwing:)" }
  }
  return nil
}

struct Token {
  let start: Int
  let end: Int
  let name: String
}

func tokens(in code: [UInt8]) -> [Token] {
  var found: [Token] = []
  var index = 0
  while index < code.count {
    guard code[index].isIdentifier, index == 0 || !code[index - 1].isIdentifier else {
      index += 1
      continue
    }
    var end = index
    while end < code.count, code[end].isIdentifier { end += 1 }
    found.append(Token(start: index, end: end, name: String(decoding: code[index..<end], as: UTF8.self)))
    index = end
  }
  return found
}

func functionBody(after nameEnd: Int, in code: [UInt8]) -> Range<Int>? {
  guard let open = code[nameEnd...].firstIndex(where: { [.openParen, .openBrace, .closeBrace].contains($0) }), code[open] == .openParen,
    let close = matching(.openParen, .closeParen, from: open, in: code)
  else { return nil }
  var index = close + 1
  while index < code.count {
    switch code[index] {
    case .openBrace:
      guard let end = matching(.openBrace, .closeBrace, from: index, in: code) else { return nil }
      return index + 1..<end
    case .closeBrace, UInt8(ascii: ";"):
      return nil
    default:
      if code[index].isIdentifier, !code[index - 1].isIdentifier {
        var end = index
        while end < code.count, code[end].isIdentifier { end += 1 }
        if declarationKeywords.contains(String(decoding: code[index..<end], as: UTF8.self)) { return nil }
        index = end
      } else {
        index += 1
      }
    }
  }
  return nil
}

/// The functions of this file whose own body resumes a continuation, so a call to one under a lock resumes it there too.
func resumingFunctions(in code: [UInt8], tokens: [Token]) -> Set<String> {
  var names: Set<String> = []
  for (offset, token) in tokens.enumerated() where token.name == "func" && offset + 1 < tokens.count {
    let name = tokens[offset + 1]
    guard skipWhitespace(from: token.end, in: code) == name.start, let body = functionBody(after: name.end, in: code) else { continue }
    if body.contains(where: { continuationCall(at: $0, in: code) != nil }) { names.insert(name.name) }
  }
  return names
}

func helperCall(_ token: Token, in code: [UInt8], helpers: Set<String>) -> String? {
  guard helpers.contains(token.name), word(before: token.start, in: code) != "func" else { return nil }
  let paren = skipWhitespace(from: token.end, in: code)
  guard paren < code.count, code[paren] == .openParen else { return nil }
  guard token.start > 0, code[token.start - 1] == UInt8(ascii: ".") else { return "\(token.name)(…), which resumes a continuation," }
  let receiver = word(before: token.start - 1, in: code)
  return receiver == "self" || receiver == "Self" ? "\(receiver).\(token.name)(…), which resumes a continuation," : nil
}

func hits(in source: [UInt8], path: String) -> [Hit] {
  let masked = Masked(source)
  let code = masked.code
  let lines = lineNumbers(of: code)
  let tokens = tokens(in: code)
  let helpers = resumingFunctions(in: code, tokens: tokens)
  var found: [Int: Hit] = [:]
  for token in tokens where lockCalls.contains(token.name) && word(before: token.start, in: code) != "func" {
    guard let body = lockBody(after: token.end, in: code), !masked.allowedLines.contains(lines[token.start]) else { continue }
    for position in body where found[position] == nil && !masked.allowedLines.contains(lines[position]) {
      guard let call = continuationCall(at: position, in: code) else { continue }
      found[position] = Hit(path: path, line: lines[position], call: call, lockLine: lines[token.start])
    }
    for inner in tokens where body.contains(inner.start) && found[inner.start] == nil && !masked.allowedLines.contains(lines[inner.start]) {
      guard let call = helperCall(inner, in: code, helpers: helpers) else { continue }
      found[inner.start] = Hit(path: path, line: lines[inner.start], call: call, lockLine: lines[token.start])
    }
  }
  return found.values.sorted()
}

func swiftFiles(under base: URL) -> [URL] {
  var isDirectory: ObjCBool = false
  guard FileManager.default.fileExists(atPath: base.path, isDirectory: &isDirectory) else { return [] }
  guard isDirectory.boolValue else { return base.pathExtension == "swift" ? [base] : [] }
  guard let enumerator = FileManager.default.enumerator(at: base, includingPropertiesForKeys: [.isDirectoryKey]) else { return [] }
  var files: [URL] = []
  for case let url as URL in enumerator {
    let name = url.lastPathComponent
    if (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true, name.hasPrefix(".") || skippedDirectories.contains(name) {
      enumerator.skipDescendants()
    } else if url.pathExtension == "swift" {
      files.append(url)
    }
  }
  return files
}

let arguments = Array(CommandLine.arguments.dropFirst())
let bases = arguments.isEmpty ? defaultRoots.map { root.appending(path: $0) } : arguments.map { URL(filePath: $0) }
let files = bases.flatMap(swiftFiles).sorted { $0.path < $1.path }
var found: [Hit] = []
for file in files {
  guard let data = FileManager.default.contents(atPath: file.path) else {
    FileHandle.standardError.write(Data("check-stream-locks: cannot read \(file.path)\n".utf8))
    exit(1)
  }
  let path = file.path.hasPrefix(root.path + "/") ? String(file.path.dropFirst(root.path.count + 1)) : file.path
  found += hits(in: Array(data), path: path)
}
guard found.isEmpty else {
  FileHandle.standardError.write(Data((found.map(\.description) + [""]).joined(separator: "\n").utf8))
  FileHandle.standardError.write(
    Data("check-stream-locks: \(found.count) continuation call(s) under a lock; see AGENTS.md, or mark a lock its onTermination never takes with // yield-under-lock: <why>\n".utf8)
  )
  exit(1)
}
print("check-stream-locks: \(files.count) files, no continuation resumed under a lock")
