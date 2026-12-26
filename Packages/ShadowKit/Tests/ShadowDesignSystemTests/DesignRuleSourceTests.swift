import Foundation
import Testing

@Suite("Design system source rules", TestTimeLimit.quick)
struct DesignRuleSourceTests {
  private static let repository = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../..").standardizedFileURL

  private static var glass: Regex<Substring> { #/\.glassEffect\(|GlassEffectContainer|\.glassEffectID\(|\.buttonStyle\(\.glass/# }
  private static var material: Regex<Substring> { #/\.(?:ultraThin|thin|regular|thick|ultraThick)Material\b|NSVisualEffectView|UIVisualEffectView|UIBlurEffect/# }
  private static var literalColour: Regex<Substring> {
    #/\bColor\(\s*(?:\.sRGB|\.displayP3|red:|white:|hue:)|\b(?:UI|NS)Color\(\s*(?:red:|white:|hue:|srgbRed:)|(?:\bColor|(?:foregroundStyle|foregroundColor|tint|fill|background|stroke|strokeBorder|border)\(\s*|\bcolor:\s*|\?\s*|\?\s*[\w.]+\s*:\s*)\.(?:red|blue|green|black|white|gray|orange|yellow|pink|purple|teal|indigo|mint|cyan|brown)\b|#colorLiteral/#
  }
  private static let exemptUses = [
    (file: "ShadowDesignSystem/Components/Navigation/ShadowToolbarItems.swift", use: ".buttonStyle(.glassProminent)"),
    (file: "ShadowAppShell/Sync/Keys/KeyCodeImage.swift", use: "CIImage(color: .white)"),
    (file: "ShadowDesignSystem/Components/Presentation/ShadowCommandPalette.swift", use: "colors: [.black, hasMoreBelow ? .clear : .black]"),
  ]
  private static var systemAlert: Regex<Substring> { #/\b(?:alert|confirmationDialog)\([^{]*?isPresented:/# }
  private static var userFacingText: Regex<(Substring, Substring)> {
    #/\b(?:Text|Label|Button|Toggle|Picker|TextField|Section|accessibilityLabel|accessibilityHint|accessibilityValue|navigationTitle|help)\(\s*"((?:[^"\\]|\\.)*)"/#
  }

  private struct Source {
    let path: String
    let code: String
  }

  private static func sources(under root: String) throws -> [Source] {
    let base = repository.appending(path: root)
    let files = try #require(FileManager.default.enumerator(at: base, includingPropertiesForKeys: nil))
    let found = try files.compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }.map {
      let path = String($0.path().dropFirst(repository.path().count))
      return Source(path: path, code: withoutExemptUses(withoutCommentsAndPreviews(try String(contentsOf: $0, encoding: .utf8)), in: path))
    }
    try #require(!found.isEmpty, "no Swift source under \(root)")
    return found
  }

  private static func withoutExemptUses(_ code: String, in path: String) -> String {
    exemptUses.filter { path.hasSuffix($0.file) }.reduce(code) { $0.replacing($1.use, with: "") }
  }

  private static func withoutCommentsAndPreviews(_ text: String) -> String {
    var kept: [Substring] = []
    var previewDepth: Int?
    for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
      let trimmed = line.drop { $0 == " " }
      if trimmed.hasPrefix("//") {
        kept.append("")
        continue
      }
      if previewDepth == nil && trimmed.hasPrefix("#Preview") { previewDepth = 0 }
      guard let depth = previewDepth else {
        kept.append(line)
        continue
      }
      let next = depth + line.count { $0 == "{" } - line.count { $0 == "}" }
      previewDepth = next <= 0 && line.contains("}") ? nil : next
      kept.append("")
    }
    return kept.joined(separator: "\n")
  }

  private static func shippedSources() throws -> [Source] {
    var all = try sources(under: "Packages/ShadowKit/Sources/ShadowDesignSystem") + sources(under: "Packages/ShadowKit/Sources/ShadowAppShell")
    for app in ["Accrue", "NovelForge"] { all += try sources(under: "Apps/\(app)/Sources") }
    return all
  }

  private static func offenders(of pattern: Regex<Substring>, in sources: [Source]) -> [String] {
    sources.flatMap { source in
      source.code.split(separator: "\n", omittingEmptySubsequences: false).enumerated().filter { $0.element.contains(pattern) }.map { "\(source.path):\($0.offset + 1)" }
    }
  }

  private static func words(_ literal: Substring) -> Bool {
    literal.replacing(#/\\u\{[0-9A-Fa-f]+\}/#, with: "").replacing(#/\\\((?:[^()]|\((?:[^()]|\([^()]*\))*\))*\)/#, with: "").contains { $0.isLetter }
  }

  @Test("should draw glass only through the design system's glass layer")
  func shouldKeepGlassInTheGlassLayer() throws {
    let sources = try Self.shippedSources().filter { !$0.path.contains("ShadowDesignSystem/Glass/") }
    #expect(Self.offenders(of: Self.glass, in: sources) == [])
  }

  @Test("should use system materials only in the design system's glass layer")
  func shouldKeepMaterialsInTheGlassLayer() throws {
    let sources = try Self.shippedSources().filter { !$0.path.contains("ShadowDesignSystem/Glass/") }
    #expect(Self.offenders(of: Self.material, in: sources) == [])
  }

  @Test("should take every colour from a token")
  func shouldUseNoLiteralColour() throws {
    let sources = try Self.shippedSources().filter { !$0.path.contains("ShadowDesignSystem/Tokens/") }
    #expect(Self.offenders(of: Self.literalColour, in: sources) == [])
  }

  @Test("should ask only through the shared alerts, whose buttons read on an alert's glass")
  func shouldAskThroughSharedAlerts() throws {
    let sources = try Self.shippedSources() + ["Catalog", "Reader"].flatMap { try Self.sources(under: "Apps/\($0)/Sources") }
    let offenders = sources.filter { !$0.path.hasSuffix("Presentation/ShadowAlert.swift") && $0.code.contains(Self.systemAlert) }.map(\.path)
    #expect(offenders == [])
  }

  @Test("should ship no user-facing words in the design system")
  func shouldKeepTheDesignSystemFreeOfStrings() throws {
    let offenders = try Self.sources(under: "Packages/ShadowKit/Sources/ShadowDesignSystem").flatMap { source in
      source.code.matches(of: Self.userFacingText).filter { Self.words($0.output.1) }.map { "\(source.path): \($0.output.1)" }
    }
    #expect(offenders == [])
  }

  @Test("should recognise each kind of breach")
  func shouldRecogniseBreaches() {
    #expect(".glassEffect(.regular)".contains(Self.glass))
    #expect(".background(.ultraThinMaterial)".contains(Self.material))
    #expect(".alert(\n  Text(\"Delete?\"), isPresented: $asks".contains(Self.systemAlert) && ".confirmationDialog(title, isPresented: $asks".contains(Self.systemAlert))
    #expect(!".shadowAlert(title, isPresented: $asks".contains(Self.systemAlert) && !"badge: .alert(3)".contains(Self.systemAlert))
    let colours = [
      "Color(red: 1, green: 0, blue: 0)", ".foregroundStyle(.white)", "Color.red", ".background(.white)", ".stroke(.black)", ".strokeBorder(.red)", ".border(.gray)",
      ".shadow(color: .black, radius: 2)", "flag ? .white : .black", "flag ? ShadowColor.accent : .black",
    ]
    for colour in colours { #expect(colour.contains(Self.literalColour), "\(colour)") }
    for token in ["ShadowColor.textPrimary", ".background(ShadowColor.surfaceApp)", "flag ? .headline : .body", ".background(.clear)"] {
      #expect(!token.contains(Self.literalColour), "\(token)")
    }
    let toolbar = "ShadowDesignSystem/Components/Navigation/ShadowToolbarItems.swift"
    #expect(!Self.withoutExemptUses("button.buttonStyle(.glassProminent)", in: toolbar).contains(Self.glass))
    #expect(Self.withoutExemptUses("content.glassEffect(.regular)", in: toolbar).contains(Self.glass))
    #expect(#"Text("Save")"#.firstMatch(of: Self.userFacingText).map { Self.words($0.output.1) } == true)
    #expect(#"Text("\(position(current)) · \(titles[current])")"#.firstMatch(of: Self.userFacingText).map { Self.words($0.output.1) } == false)
    #expect(Self.withoutCommentsAndPreviews("a\n#Preview {\n  Text(\"x\")\n}\nb") == "a\n\n\n\nb")
  }
}
