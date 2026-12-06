import Foundation

public enum ImageSource: Hashable, Sendable {
  case local(id: String)
  case remote(String)
  case missing(String)

  public var isRemote: Bool {
    guard case .remote = self else { return false }
    return true
  }
}

public struct ListBlock: Hashable, Sendable {
  public let isOrdered: Bool
  public let start: Int
  public let items: [[InlineRun]]

  public init(isOrdered: Bool, start: Int = 1, items: [[InlineRun]]) {
    self.isOrdered = isOrdered
    self.start = start
    self.items = items
  }
}

public struct ImageBlock: Hashable, Sendable {
  public let source: ImageSource
  public let alt: String

  public init(source: ImageSource, alt: String) {
    self.source = source
    self.alt = alt
  }
}

public enum Block: Hashable, Sendable {
  case heading(level: Int, runs: [InlineRun])
  case paragraph([InlineRun])
  case blockquote([Block])
  case list(ListBlock)
  case thematicBreak
  case image(ImageBlock)
  case codeBlock(language: String?, text: String)
}

public indirect enum InlineRun: Hashable, Sendable {
  case text(String)
  case emphasis([InlineRun])
  case strong([InlineRun])
  case code(String)
  case link([InlineRun], LinkTarget)
  case lineBreak
}

extension InlineRun {
  public var plainText: String {
    switch self {
    case .text(let text), .code(let text): text
    case .emphasis(let runs), .strong(let runs), .link(let runs, _): runs.plainText
    case .lineBreak: "\n"
    }
  }
}

extension Array where Element == InlineRun {
  public var plainText: String { map(\.plainText).joined() }
}

public struct LinkTarget: Hashable, Sendable {
  public enum Kind: Hashable, Sendable {
    case web
    case mail
    case refused(scheme: String)
  }

  public let destination: String
  public let kind: Kind

  public init(destination: String, kind: Kind) {
    self.destination = destination
    self.kind = kind
  }

  public var requiresConfirmation: Bool {
    switch kind {
    case .web, .mail: true
    case .refused: false
    }
  }

  public var isOpenable: Bool {
    guard case .refused = kind else { return true }
    return false
  }

  public var isRemote: Bool { kind == .web }

  public var url: URL? {
    guard isOpenable else { return nil }
    return URL(string: destination)
  }

  public static func classify(_ raw: String) -> LinkTarget {
    let destination = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let colon = destination.firstIndex(of: ":"), !destination[..<colon].contains(where: { "/?#".contains($0) }) else {
      return LinkTarget(destination: destination, kind: .refused(scheme: ""))
    }
    let scheme = destination[..<colon].lowercased()
    switch scheme {
    case "http", "https":
      guard URL(string: destination)?.host()?.isEmpty == false else { return LinkTarget(destination: destination, kind: .refused(scheme: scheme)) }
      return LinkTarget(destination: destination, kind: .web)
    case "mailto":
      return LinkTarget(destination: destination, kind: .mail)
    default:
      return LinkTarget(destination: destination, kind: .refused(scheme: scheme))
    }
  }
}
