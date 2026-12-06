import Foundation

/// `{source}/index.json`. The format tag and version are read first, so a file of another kind or a newer major version is refused by name before its
/// members are judged.
public struct CatalogIndex: Codable, Equatable, Sendable {
  public static let format = ReaderCore.catalogFormat
  public static let version = 1

  public struct Shard: Codable, Equatable, Sendable {
    public let path: CatalogPath
    public let count: Int
    public let bytes: Int
    public let sha256: ContentDigest

    public init(path: CatalogPath, count: Int, bytes: Int, sha256: ContentDigest) {
      self.path = path
      self.count = count
      self.bytes = bytes
      self.sha256 = sha256
    }

    private enum CodingKeys: String, CodingKey {
      case path, count, bytes, sha256
    }

    public init(from decoder: any Decoder) throws {
      let container = try decoder.container(keyedBy: CodingKeys.self)
      path = try container.decode(CatalogPath.self, forKey: .path)
      count = try container.count(.count, maximum: CatalogLimits.entriesPerShard)
      bytes = try container.count(.bytes, maximum: CatalogLimits.shardBytes)
      sha256 = try container.digest(.sha256)
    }

    public func encode(to encoder: any Encoder) throws {
      var container = encoder.container(keyedBy: CodingKeys.self)
      try container.encode(path, forKey: .path)
      try container.encode(count, forKey: .count)
      try container.encode(bytes, forKey: .bytes)
      try container.encode(sha256.hex, forKey: .sha256)
    }
  }

  public struct Capabilities: Codable, Equatable, Sendable {
    /// Named for catalogs too large to mirror; this version never follows it.
    public let search: String?

    public init(search: String? = nil) {
      self.search = search
    }

    private enum CodingKeys: String, CodingKey {
      case search
    }

    public init(from decoder: any Decoder) throws {
      let container = try decoder.container(keyedBy: CodingKeys.self)
      let search = (try? container.decodeIfPresent(String.self, forKey: .search)) ?? nil
      self.search = search.flatMap { $0.utf8.count <= CatalogLimits.textBytes ? CatalogText.cleaned($0) : nil }
    }
  }

  public let version: Int
  public let name: String
  public let contact: String
  public let updatedAtMillis: Int64
  public let count: Int
  public let shards: [Shard]
  public let updates: CatalogPath?
  public let capabilities: Capabilities

  public init(
    name: String, contact: String, updatedAtMillis: Int64, count: Int, shards: [Shard], updates: CatalogPath?, capabilities: Capabilities = Capabilities()
  ) {
    version = Self.version
    self.name = name
    self.contact = contact
    self.updatedAtMillis = updatedAtMillis
    self.count = count
    self.shards = shards
    self.updates = updates
    self.capabilities = capabilities
  }

  private enum CodingKeys: String, CodingKey {
    case format, version, name, contact, updatedAt, count, shards, updates, capabilities
  }

  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let format = try container.decodeIfPresent(String.self, forKey: .format) ?? ""
    guard format == Self.format else { throw CatalogError.wrongFormat(format) }
    version = try container.decode(Int.self, forKey: .version)
    guard version <= Self.version else { throw CatalogError.unsupportedVersion(version) }
    guard version >= 1 else { throw ContractViolation(reason: "version \(version) is not a version") }
    name = try container.text(.name)
    contact = try container.text(.contact)
    updatedAtMillis = try container.instant(.updatedAt)
    count = try container.count(.count, maximum: CatalogLimits.catalogEntries)
    shards = try container.decode([Shard].self, forKey: .shards)
    guard shards.count <= CatalogLimits.shards else { throw ContractViolation(reason: "it lists more than \(CatalogLimits.shards) shards") }
    guard Set(shards.map(\.path)).count == shards.count else { throw ContractViolation(reason: "a shard path is listed twice") }
    guard shards.reduce(0, { $0 + $1.bytes }) <= CatalogLimits.catalogShardBytes else {
      throw ContractViolation(reason: "its shards add up to more than \(CatalogLimits.catalogShardBytes) bytes")
    }
    guard shards.reduce(0, { $0 + $1.count }) == count else { throw ContractViolation(reason: "count is not the sum of its shards' counts") }
    updates = try container.decodeIfPresent(CatalogPath.self, forKey: .updates)
    capabilities = try container.decodeIfPresent(Capabilities.self, forKey: .capabilities) ?? Capabilities()
  }

  public func encode(to encoder: any Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(Self.format, forKey: .format)
    try container.encode(version, forKey: .version)
    try container.encode(name, forKey: .name)
    try container.encode(contact, forKey: .contact)
    try container.encodeInstant(updatedAtMillis, forKey: .updatedAt)
    try container.encode(count, forKey: .count)
    try container.encode(shards, forKey: .shards)
    try container.encodeIfPresent(updates, forKey: .updates)
    try container.encode(capabilities, forKey: .capabilities)
  }

  public static func decode(_ data: Data) throws(CatalogError) -> CatalogIndex {
    try CatalogJSON.decode(CatalogIndex.self, from: data, document: .index, maximumBytes: CatalogLimits.indexBytes)
  }

  public func shardsToFetch(mirrored: [CatalogPath: ContentDigest]) -> [Shard] {
    shards.filter { mirrored[$0.path] != $0.sha256 }
  }

  public func shardsToDrop(mirrored: some Collection<CatalogPath>) -> [CatalogPath] {
    let listed = Set(shards.map(\.path))
    return mirrored.filter { !listed.contains($0) }.sorted()
  }
}
