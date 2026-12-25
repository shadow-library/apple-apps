import ShadowCore

/// Where in a block's attributes a text is.
public enum AttributePlace: Hashable, Sendable, StoredValue {
  /// Of a picture, file or bookmark.
  case caption
  /// Of a table row.
  case cell(column: String)
  /// One only a newer build knows.
  case unknown(JSONValue)

  public init?(stored: JSONValue) {
    if stored == .string(Self.captionName) {
      self = .caption
    } else if let members = stored.objectValue, members.count == 1, let column = members[Self.cellName]?.stringValue {
      self = .cell(column: column)
    } else {
      self = .unknown(stored)
    }
  }

  public var stored: JSONValue {
    switch self {
    case .caption: .string(Self.captionName)
    case .cell(let column): .object([Self.cellName: .string(column)])
    case .unknown(let json): json
    }
  }

  private static let captionName = "caption"
  private static let cellName = "cell"
}

/// The layout of a block's texts among its attributes, which their versions have too.
protocol AttributeTexts: StoredObject {}

extension AttributeTexts {
  func json(at place: AttributePlace) -> JSONValue? {
    switch place {
    case .caption: members[AttributeMember.caption]
    case .cell(let column): members[AttributeMember.cells]?[column]
    case .unknown: nil
    }
  }

  /// Sets one cell by itself: setting them as a whole would drop those this build cannot read.
  mutating func setValue(_ value: (some StoredValue)?, at place: AttributePlace) {
    let json = value?.stored
    switch place {
    case .caption: members[AttributeMember.caption] = json
    case .cell(let column):
      var cells = members[AttributeMember.cells]?.objectValue ?? [:]
      cells[column] = json
      members[AttributeMember.cells] = cells.isEmpty ? nil : .object(cells)
    case .unknown: break
    }
  }

  /// In an order that is the same on every device.
  var places: [AttributePlace] {
    (members[AttributeMember.caption] == nil ? [] : [.caption]) + (members[AttributeMember.cells]?.objectValue ?? [:]).keys.sorted().map { .cell(column: $0) }
  }
}

enum AttributeMember {
  static let caption = "caption"
  static let cells = "cells"
  static let versions = "versions"
}

/// How often each device changed the texts among a block's attributes. A text nobody changed since its block was made has no version, which every other one covers.
/// They are stored inside the attributes, since a merge that takes one device's texts has to take their versions with them, but are no part of what a block holds:
/// a copy of a block starts anew.
struct AttributeVersions: AttributeTexts {
  var members: [String: JSONValue] = [:]

  subscript(place: AttributePlace) -> TextVersion {
    get { json(at: place).flatMap(TextVersion.init(stored:)) ?? TextVersion() }
    set { setValue(newValue.counts.isEmpty ? nil : newValue, at: place) }
  }

  func joined(with other: AttributeVersions) -> AttributeVersions {
    var joined = self
    for place in other.places { joined[place] = self[place].joined(with: other[place]) }
    return joined
  }

  mutating func merge(_ newer: AttributeVersions) { merge(newer, at: newer.places) }
  mutating func merge(_ newer: AttributeVersions, at places: [AttributePlace]) { for place in places { self[place] = newer[place] } }
}

/// The versions of every text of one block.
struct BlockVersions: Hashable, Sendable {
  var text = TextVersion()
  var attributes = AttributeVersions()

  /// No place is the block's own text.
  subscript(place: AttributePlace?) -> TextVersion {
    guard let place else { return text }
    return attributes[place]
  }
}

/// A text of a block with the version it was written as; no place is the block's own text.
struct VersionedText: Hashable, Sendable {
  let place: AttributePlace?
  let text: RichText
  let version: TextVersion
}

extension BlockRecord {
  var versions: BlockVersions { BlockVersions(text: text?.version ?? TextVersion(), attributes: attributeVersions) }

  func text(at place: AttributePlace?) -> RichText {
    guard let place else { return text?.text ?? .empty }
    return attributes.text(at: place)
  }

  func versionedText(at place: AttributePlace?) -> VersionedText { VersionedText(place: place, text: text(at: place), version: versions[place]) }

  /// The block's own text and every other one somebody changed since the block was made. One this build cannot read is left to the devices that can: here it would
  /// pass for an emptied one.
  var versionedTexts: [VersionedText] {
    let places = attributeVersions.places.filter { place in attributes.json(at: place).map { RichText(stored: $0) != nil } ?? true }
    return (text == nil ? [] : [versionedText(at: nil)]) + places.map { versionedText(at: $0) }
  }

  mutating func setText(_ text: RichText, at place: AttributePlace?, version: TextVersion) {
    guard let place else {
      var changed = self.text ?? BlockText(text)
      changed.text = text
      changed.version = version
      self.text = changed
      return
    }
    attributes.setText(text, at: place)
    attributeVersions[place] = version
  }
}
