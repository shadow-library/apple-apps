import Foundation

public enum RelocationQuality: Hashable, Sendable {
  case exact
  case movedByHash
  case approximateByFraction
}

public struct Relocation: Hashable, Sendable {
  public let anchor: ReadingAnchor
  public let quality: RelocationQuality

  public init(anchor: ReadingAnchor, quality: RelocationQuality) {
    self.anchor = anchor
    self.quality = quality
  }
}

public struct ReadingAnchor: Hashable, Sendable {
  public let chapter: ChapterID
  public let fraction: ReadingFraction
  public let paragraphIndex: Int
  public let paragraphHash: ParagraphHash?

  public init(chapter: ChapterID, fraction: ReadingFraction, paragraphIndex: Int, paragraphHash: ParagraphHash?) {
    self.chapter = chapter
    self.fraction = fraction
    self.paragraphIndex = max(0, paragraphIndex)
    self.paragraphHash = paragraphHash
  }

  public init(position: ReadingPosition) {
    self.init(chapter: position.chapter, fraction: position.fraction, paragraphIndex: position.paragraphIndex, paragraphHash: position.paragraphHash)
  }

  public init(chapter: ChapterID, paragraphIndex: Int, in document: ChapterDocument) {
    let paragraph = document.paragraphs.indices.contains(paragraphIndex) ? document.paragraphs[paragraphIndex] : nil
    self.init(
      chapter: chapter, fraction: Self.fraction(ofParagraph: paragraphIndex, in: document), paragraphIndex: paragraph?.index ?? 0, paragraphHash: paragraph?.hash)
  }

  public var position: ReadingPosition {
    ReadingPosition(chapter: chapter, fraction: fraction, paragraphIndex: paragraphIndex, paragraphHash: paragraphHash)
  }

  public func relocate(in document: ChapterDocument) -> Relocation {
    let paragraphs = document.paragraphs
    guard !paragraphs.isEmpty else { return Relocation(anchor: moved(to: nil, fraction: .start), quality: .approximateByFraction) }
    guard let hash = paragraphHash else { return byFraction(in: document) }
    if paragraphs.indices.contains(paragraphIndex), paragraphs[paragraphIndex].hash == hash { return Relocation(anchor: self, quality: .exact) }
    let nearest = paragraphs.filter { $0.hash == hash }.min { abs($0.index - paragraphIndex) < abs($1.index - paragraphIndex) }
    guard let match = nearest else { return byFraction(in: document) }
    return Relocation(anchor: moved(to: match, fraction: retainedFraction(inParagraph: match.index, of: document)), quality: .movedByHash)
  }

  private func byFraction(in document: ChapterDocument) -> Relocation {
    let count = document.paragraphs.count
    let index = min(count - 1, Int((fraction.value * Double(count)).rounded(.down)))
    return Relocation(anchor: moved(to: document.paragraphs[index], fraction: fraction), quality: .approximateByFraction)
  }

  private func moved(to paragraph: ParagraphIdentity?, fraction: ReadingFraction) -> ReadingAnchor {
    ReadingAnchor(chapter: chapter, fraction: fraction, paragraphIndex: paragraph?.index ?? 0, paragraphHash: paragraph?.hash)
  }

  private func retainedFraction(inParagraph index: Int, of document: ChapterDocument) -> ReadingFraction {
    let count = Double(document.paragraphs.count)
    let start = Double(index) / count
    let isLast = index == document.paragraphs.count - 1
    let end = isLast ? 1 : Double(index + 1) / count
    guard fraction.value >= start, fraction.value < end || isLast else { return Self.fraction(ofParagraph: index, in: document) }
    return fraction
  }

  private static func fraction(ofParagraph index: Int, in document: ChapterDocument) -> ReadingFraction {
    let count = document.paragraphs.count
    guard count > 0 else { return .start }
    guard index < count - 1 else { return .end }
    return ReadingFraction(clamping: Double(max(0, index)) / Double(count))
  }
}
