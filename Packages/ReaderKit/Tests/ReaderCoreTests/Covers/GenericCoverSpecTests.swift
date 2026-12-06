import Testing

@testable import ReaderCore

@Suite("Generic cover spec", TestTimeLimit.quick)
struct GenericCoverSpecTests {
  private static let frozen: [(id: String, layout: CoverLayout, palette: Int, fallback: CoverOrnament)] = [
    ("novel-alpha", .frame, 4, .forest), ("novel-beta", .band, 5, .tech), ("the-long-voyage", .frame, 3, .city), ("shadow-reader", .frame, 3, .plain),
    ("moonlit-garden", .plate, 3, .sea), ("iron-crown", .frame, 0, .magic), ("quiet-hour", .plate, 2, .sea), ("nine-lives", .band, 2, .mystery),
    ("paper-moon", .plate, 2, .love), ("oakwood", .band, 4, .war),
  ]

  private func spec(_ id: String, title: String = "Title", author: String? = "Author", tag: String? = nil) throws -> GenericCoverSpec {
    GenericCoverSpec(novelID: try #require(NovelID(id)), title: title, author: author, firstTag: tag)
  }

  @Test func shouldKeepTheFrozenLayoutPaletteAndFallbackOrnamentPerNovelID() throws {
    for row in Self.frozen {
      let spec = try spec(row.id)
      #expect(spec.layout == row.layout, "\(row.id) layout")
      #expect(spec.paletteIndex == row.palette, "\(row.id) palette")
      #expect(spec.ornament == row.fallback, "\(row.id) ornament")
    }
  }

  @Test func shouldBeIdenticalAcrossRepeatedConstruction() throws {
    for row in Self.frozen { #expect(try spec(row.id, tag: "Fantasy") == spec(row.id, tag: "Fantasy")) }
  }

  @Test func shouldNotDependOnTitleOrAuthorForLayoutAndPalette() throws {
    let first = try spec("novel-alpha", title: "One", author: "A")
    let second = try spec("novel-alpha", title: "A very different title", author: nil)
    #expect(first.layout == second.layout && first.paletteIndex == second.paletteIndex)
  }

  @Test func shouldKeepPaletteIndexesInRange() throws {
    for index in 0..<200 { #expect((0..<GenericCoverSpec.paletteCount).contains(try spec("novel-\(index)").paletteIndex)) }
  }

  @Test func shouldUseEveryLayoutAndPaletteAcrossManyNovels() throws {
    let specs = try (0..<300).map { try spec("novel-\($0)") }
    #expect(Set(specs.map(\.layout)) == Set(CoverLayout.allCases))
    #expect(Set(specs.map(\.paletteIndex)).count == GenericCoverSpec.paletteCount)
    #expect(Set(specs.map(\.ornament)) == Set(CoverOrnament.allCases))
  }

  @Test(arguments: [
    ("Sea", CoverOrnament.sea), ("pirates", .sea), ("Sci-Fi", .space), ("Space Opera", .space), ("Forest", .forest), ("Urban Fantasy", .magic), ("City", .city),
    ("Romance", .love), ("Military", .war), ("Fantasy", .magic), ("Detective", .mystery), ("Cyberpunk", .tech), ("LitRPG", .tech), ("AI", .tech), ("玄幻", .magic),
    ("科幻", .space), ("都市", .city),
  ])
  func shouldChooseTheOrnamentFromTheFirstTag(tag: String, expected: CoverOrnament) throws {
    #expect(try spec("novel-alpha", tag: tag).ornament == expected)
  }

  @Test func shouldNotMatchKeywordsInsideOtherWords() throws {
    #expect(try spec("novel-alpha", tag: "fair").ornament == spec("novel-alpha").ornament)
    #expect(try spec("novel-alpha", tag: "   ").ornament == spec("novel-alpha").ornament)
    #expect(try spec("novel-alpha", tag: "Unlisted Genre").ornament == spec("novel-alpha").ornament)
  }

  @Test func shouldTrimAndCollapseTheAuthorLine() throws {
    #expect(try spec("x", author: "  Jane \n  Q.  Doe ").author == "Jane Q. Doe")
    #expect(try spec("x", author: nil).author == "")
    let long = try spec("x", author: String(repeating: "a", count: 500)).author
    #expect(long.count == GenericCoverSpec.maxAuthorCharacters && long.hasSuffix("…"))
  }

  @Test func shouldFitTheTitleToTheChosenLayout() throws {
    let spec = try spec("novel-beta", title: "The Long and Winding Road Home")
    #expect(spec.layout == .band)
    #expect(spec.title.lines.count <= CoverLayout.band.maxTitleLines)
  }

  @Test func shouldPreferSuppliedThenCatalogThenGenerated() throws {
    let generated = try spec("x")
    #expect(CoverSource.resolve(supplied: "s", catalogThumbnail: "c", generated: generated) == .supplied("s"))
    #expect(CoverSource.resolve(supplied: nil, catalogThumbnail: "c", generated: generated) == .catalogThumbnail("c"))
    #expect(CoverSource<String>.resolve(supplied: nil, catalogThumbnail: nil, generated: generated) == .generated(generated))
  }
}
