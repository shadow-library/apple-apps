import ShadowCore

extension ViewRecord {
  /// The tags its filter asks for and its hidden groups stand for, with whatever has the form of an id in what only a newer build can read.
  var namedTags: [TagID] { (filter?.tags ?? []) + (grouping?.field == .tags ? grouping?.hidden.compactMap { TagID($0) } ?? [] : []) }

  /// The view with other tags in its filter and among its hidden groups; one without another is left out.
  func mappingTags(_ other: (TagID) -> TagID?) -> ViewRecord {
    var view = self
    view.filter = filter?.mappingTags(other)
    if let hidden = grouping?.hidden, grouping?.field == .tags { view.grouping?.hidden = hidden.map { name in TagID(name).flatMap(other)?.text ?? name } }
    return view
  }
}

extension FilterNode {
  fileprivate var tags: [TagID] {
    switch self {
    case .all(let nodes), .any(let nodes): nodes.flatMap(\.tags)
    case .condition(let condition): (condition.operand.tags ?? []) + condition.rest.completing([:]).values.flatMap(\.strings).compactMap { TagID($0) }
    case .unknown(let json): json.strings.compactMap { TagID($0) }
    }
  }

  fileprivate func mappingTags(_ other: (TagID) -> TagID?) -> FilterNode {
    func follow(_ json: JSONValue) -> JSONValue { json.mappingStrings { text in TagID(text).flatMap(other)?.text ?? text } }
    switch self {
    case .all(let nodes): return .all(nodes.map { $0.mappingTags(other) })
    case .any(let nodes): return .any(nodes.map { $0.mappingTags(other) })
    case .unknown(let json): return .unknown(follow(json))
    case .condition(var condition):
      if let tags = condition.operand.tags {
        var seen = Set<TagID>()
        condition.operand = .tags(tags.compactMap(other).filter { seen.insert($0).inserted })
      }
      condition.rest = condition.rest.mapping(follow)
      return .condition(condition)
    }
  }
}

extension FilterOperand {
  fileprivate var tags: [TagID]? { if case .tags(let tags) = self { tags } else { nil } }
}
