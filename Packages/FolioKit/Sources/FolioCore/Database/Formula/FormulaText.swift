import ShadowCore

/// A field of the database a formula can name, with what it is called now.
public struct FormulaField: Hashable, Sendable, Identifiable {
  public let key: FieldKey
  public let name: String
  /// The stored formula of a formula property.
  public let formula: String?
  let kind: FormulaKind

  public var id: FieldKey { key }

  public init(_ property: PropertyRecord) {
    key = .property(property.id)
    name = property.name
    formula = property.type == .formula ? property.config.formula : nil
    kind = FormulaKind(property.type.known, config: property.config)
  }

  /// One of the fields every row has, by the name the app shows for it.
  public init(_ key: FieldKey, named name: String) {
    self.key = key
    self.name = name
    formula = nil
    kind =
      switch key {
      case .title: .text
      case .created, .edited: .date
      case .tags: .tags
      case .property, .unknown: .unknown
      }
  }
}

/// A property named in the text the owner types.
public struct FormulaReference: Hashable, Sendable {
  public let key: FieldKey
  /// UTF-16 offsets of the whole `prop("…")`.
  public let range: Range<Int>
  /// False for a property that is gone.
  public let isKnown: Bool
}

/// Turns the stored form of a formula, which names properties by id, into the one the owner types, which names them as `prop("Due date")`, and back. Names are those
/// of the moment it is made: an editor keeps the one it opened with until it is done, so that a rename arriving meanwhile changes nothing in it.
public struct FormulaText: Sendable {
  public let fields: [FormulaField]

  private let shown: [FieldKey: String]
  private let keys: [String: FieldKey]
  private let folded: [String: [FieldKey]]
  /// By what they are called, without the numbers that tell namesakes apart.
  private let bare: [String: [FieldKey]]

  /// Starts the name a property that is gone is shown by. Its id follows, so that the formula works again if the property comes back.
  private static let gone = "deleted:"

  public init(_ fields: [FormulaField]) {
    var seen = Set<FieldKey>()
    let fields = fields.filter { seen.insert($0.key).inserted }
    self.fields = fields
    var shown = [FieldKey: String]()
    var keys = [String: FieldKey]()
    let own = Set(fields.map(\.name))
    // Properties come first, since what the app calls a row's own fields differs between languages.
    for field in fields.filter(\.isProperty) + fields.filter({ !$0.isProperty }) {
      var name = field.name
      var number = 2
      while keys[name] != nil || (number > 2 && own.contains(name)) {
        name = "\(field.name) (\(number))"
        number += 1
      }
      keys[name] = field.key
      shown[field.key] = name
    }
    self.shown = shown
    self.keys = keys
    folded = Dictionary(grouping: fields.map(\.key)) { key in Self.folded(shown[key] ?? "") }
    bare = Dictionary(grouping: fields) { Self.folded($0.name) }.mapValues { $0.map(\.key) }
  }

  /// The name a formula shows for a field, told apart from another of the same name by a number.
  public func name(of key: FieldKey) -> String {
    if let name = shown[key] { return name }
    guard case .property(let id) = key else { return key.text }
    return Self.gone + id.text
  }

  /// The form the owner types. A formula that cannot be read is shown too, as far as it can be told what it names.
  public func displayed(_ stored: String) -> String {
    rewritten(stored) { text in FieldKey(text).map { name(of: $0) } }
  }

  /// The form to store. It throws what keeps the formula from working: a fault of the text, or a function, a name or a property that does not exist.
  public func stored(_ typed: String) throws(FormulaSyntaxError) -> String {
    let (formula, mentions) = try Formula.parse(typed, names: names)
    if let issue = formula.issues.first { throw FormulaSyntaxError(issue: issue) }
    return try Self.stored(typed, mentions)
  }

  /// The properties a typed formula names, for showing them as tokens. It needs no complete formula and leaves out names of no property.
  public func references(in typed: String) -> [FormulaReference] {
    Self.literals(in: FormulaLexer(typed).tokens).compactMap { literal in
      guard case .field(let key) = match(literal.text) else { return nil }
      return FormulaReference(key: key, range: literal.range, isKnown: shown[key] != nil)
    }
  }

  /// Ids are longer than most names, so the stored form can be too long when the typed one is not.
  static func stored(_ typed: String, _ mentions: [FormulaMention]) throws(FormulaSyntaxError) -> String {
    let parts = mentions.map { mention in
      let name = FormulaLexer.quoted(mention.key.text)
      return mention.literal.map { ($0, name) } ?? (mention.range, "\(FormulaFunction.prop.rawValue)(\(name))")
    }
    let stored = FormulaSource.replacing(parts, in: typed)
    let end = typed.utf16.count
    guard stored.utf16.count <= FormulaLimits.length else { throw FormulaSyntaxError(issue: FormulaIssue(.tooLong, end..<end, in: typed)) }
    return stored
  }

  var names: FormulaNames { FormulaNames(quoted: { match($0) }, bare: { bareMatch($0) }) }

  static func folded(_ name: String) -> String { name.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ") }

  /// By the exact name, then by the only one that is the same but for case and spaces, then by what a stored formula says.
  private func match(_ name: String) -> FormulaNames.Match {
    if let key = keys[name] { return .field(key) }
    let similar = folded[Self.folded(name)] ?? []
    if similar.count == 1 { return .field(similar[0]) }
    if !similar.isEmpty { return .ambiguous }
    if name.hasPrefix(Self.gone), let id = PropertyID(String(name.dropFirst(Self.gone.count))) { return .field(.property(id)) }
    guard let key = FieldKey(name), shown[key] != nil else { return .absent }
    return .field(key)
  }

  /// A word that stands for itself has to name one property only: two of the same name are never guessed between.
  private func bareMatch(_ name: String) -> FormulaNames.Match {
    let named = bare[Self.folded(name)] ?? []
    if named.count > 1 { return .ambiguous }
    return named.first.map { .field($0) } ?? .absent
  }

  private func rewritten(_ source: String, _ name: (String) -> String?) -> String {
    let parts = Self.literals(in: FormulaLexer(source).tokens).compactMap { literal in name(literal.text).map { (literal.literal, FormulaLexer.quoted($0)) } }
    return FormulaSource.replacing(parts, in: source)
  }

  /// Each complete `prop("…")` among the tokens.
  private static func literals(in tokens: [FormulaToken]) -> [(range: Range<Int>, literal: Range<Int>, text: String)] {
    var literals = [(range: Range<Int>, literal: Range<Int>, text: String)]()
    for index in tokens.indices.dropLast(3) where tokens[index].isProperty && tokens[index + 1].symbol == .open && tokens[index + 3].symbol == .close {
      guard let text = tokens[index + 2].text else { continue }
      literals.append((tokens[index].range.lowerBound..<tokens[index + 3].range.upperBound, tokens[index + 2].range, text))
    }
    return literals
  }
}

extension FormulaField {
  var isProperty: Bool {
    guard case .property = key else { return false }
    return true
  }
}
