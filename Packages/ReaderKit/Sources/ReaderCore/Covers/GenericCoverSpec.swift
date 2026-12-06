import CryptoKit
import Foundation

public enum CoverLayout: String, CaseIterable, Hashable, Sendable {
  case frame
  case band
  case plate

  public var maxTitleLines: Int {
    switch self {
    case .frame: 4
    case .band: 3
    case .plate: 3
    }
  }

  public var maxCharactersPerLine: Int {
    switch self {
    case .frame: 12
    case .band: 16
    case .plate: 10
    }
  }
}

public enum CoverOrnament: String, CaseIterable, Hashable, Sendable {
  case sea
  case space
  case forest
  case city
  case love
  case war
  case magic
  case mystery
  case tech
  case plain

  static let keywords: [(CoverOrnament, [String])] = [
    (.sea, ["sea", "ocean", "pirate", "pirates", "nautical", "ship", "sailing", "island", "海", "海洋", "航海"]),
    (.space, ["space", "scifi", "science", "galaxy", "star", "stars", "cosmic", "alien", "aliens", "太空", "星际", "科幻"]),
    (.forest, ["forest", "nature", "wilderness", "woods", "jungle", "farming", "森林", "田园"]),
    (.love, ["romance", "love", "romantic", "恋爱", "爱情", "言情"]),
    (.war, ["war", "military", "army", "battle", "samurai", "战争", "军事"]),
    (.magic, ["magic", "fantasy", "wizard", "sorcery", "isekai", "cultivation", "xianxia", "魔法", "玄幻", "仙侠", "奇幻"]),
    (.mystery, ["mystery", "detective", "crime", "thriller", "horror", "noir", "suspense", "悬疑", "推理", "恐怖"]),
    (.tech, ["tech", "technology", "cyberpunk", "litrpg", "gamelit", "robot", "robots", "ai", "科技", "赛博朋克"]),
    (.city, ["city", "urban", "contemporary", "office", "school", "modern", "都市", "现代"]),
  ]

  static func matching(tag: String) -> CoverOrnament? {
    let folded = tag.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).replacingOccurrences(of: "-", with: "").replacingOccurrences(of: "_", with: "")
    let words = Set(folded.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init))
    for (ornament, keywords) in Self.keywords {
      for keyword in keywords where keyword.unicodeScalars.contains(where: { !$0.isASCII }) ? folded.contains(keyword) : words.contains(keyword) { return ornament }
    }
    return nil
  }
}

public struct GenericCoverSpec: Hashable, Sendable {
  public static let paletteCount = 6
  public static let maxAuthorCharacters = 80

  private static let domain = "com.shadow.library.readercore.cover"

  public let layout: CoverLayout
  public let paletteIndex: Int
  public let ornament: CoverOrnament
  public let title: TitleLayout
  public let author: String

  public init(novelID: NovelID, title: String, author: String?, firstTag: String?) {
    var input = Data(Self.domain.utf8)
    input.append(0)
    input.append(Data(novelID.text.utf8))
    let digest = Array(SHA256.hash(data: input))
    let layout = CoverLayout.allCases[Int(digest[0]) % CoverLayout.allCases.count]
    self.layout = layout
    paletteIndex = Int(digest[1]) % Self.paletteCount
    ornament = firstTag.flatMap(CoverOrnament.matching(tag:)) ?? CoverOrnament.allCases[Int(digest[2]) % CoverOrnament.allCases.count]
    self.title = TitleLayout.fit(title, maxLinesPerLayout: layout.maxTitleLines, maxCharactersPerLine: layout.maxCharactersPerLine)
    self.author = Self.authorLine(author)
  }

  private static func authorLine(_ author: String?) -> String {
    let collapsed = (author ?? "").split(whereSeparator: \.isWhitespace).joined(separator: " ")
    guard collapsed.count > maxAuthorCharacters else { return collapsed }
    return String(collapsed.prefix(maxAuthorCharacters - 1)) + TitleLayout.ellipsis
  }
}
