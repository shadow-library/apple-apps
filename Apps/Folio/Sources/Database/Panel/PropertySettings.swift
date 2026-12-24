import FolioCore
import Foundation
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

/// What belongs to one type alone: how numbers read, the options, the other database, the rollup and the formula.
struct PropertySettings: View {
  let model: DatabaseModel
  let snapshot: DatabaseSnapshot
  let field: DatabaseField
  let property: PropertyID
  let type: PropertyType
  @Environment(PanelPath.self) private var path

  var body: some View {
    switch type {
    case .number: NumberSettings(model: model, config: field.config, property: property)
    case .select, .multiSelect, .status:
      Section {
        PanelLink(
          title: Text("Options", tableName: "Database"), value: Text(verbatim: snapshot.lookup.options(of: property).count.formatted()), symbol: "list.bullet",
          identifier: DatabaseAccessibilityID.propertyOptions
        ) { path.push(.choices(property)) }
      }
    case .date:
      Section {
        Toggle(isOn: Binding(get: { field.config.includesTime }, set: { includes in configure { $0.includesTime = includes } })) {
          Text("Start with a time", tableName: "Database")
        }
        .accessibilityIdentifier(DatabaseAccessibilityID.propertyTime)
      }
    case .relation: RelationSettings(model: model, field: field, property: property)
    case .rollup:
      RollupSettings(model: model, snapshot: snapshot, field: field, property: property)
      if field.shape == .number, !field.config.rollupFunction.isPercent { NumberSettings(model: model, config: field.config, property: property) }
    case .formula:
      Section {
        PanelLink(title: Text("Edit Formula", tableName: "Database"), symbol: "function", identifier: DatabaseAccessibilityID.propertyFormula) {
          path.push(.formula(property))
        }
      }
      if field.shape == .number { NumberSettings(model: model, config: field.config, property: property) }
    case .text, .checkbox, .url, .email, .phone, .files, .createdTime, .editedTime: EmptyView()
    }
  }

  private func configure(_ change: @escaping @Sendable (inout PropertyConfig) -> Void) { model.configure(property, change) }
}

extension DatabaseModel {
  func configure(_ property: PropertyID, _ change: @escaping @Sendable (inout PropertyConfig) -> Void) {
    configure { writes in try await writes.configureProperty(property, change) }
  }
}

struct NumberSettings: View {
  let model: DatabaseModel
  let config: PropertyConfig
  let property: PropertyID
  @Environment(PanelPath.self) private var path

  var body: some View {
    Section {
      Picker(selection: Binding(get: { config.numberStyle }, set: setStyle)) {
        ForEach(NumberStyle.allCases, id: \.self) { Text(DatabaseWords.name(of: $0)).tag($0) }
      } label: {
        Text("Number Format", tableName: "Database")
      }
      .accessibilityIdentifier(DatabaseAccessibilityID.numberStyle)
      if config.numberStyle == .currency {
        PanelLink(
          title: Text("Currency", tableName: "Database"), value: Text(verbatim: Currencies.name(config.currency ?? Currencies.own)),
          identifier: DatabaseAccessibilityID.numberCurrency
        ) { path.push(.currency(property)) }
      }
      Picker(selection: Binding(get: { config.decimals }, set: { decimals in model.configure(property) { $0.decimals = decimals } })) {
        Text("Automatic", tableName: "Database").tag(Int?.none)
        ForEach(0...6, id: \.self) { Text(verbatim: $0.formatted()).tag(Int?.some($0)) }
        if let decimals = config.decimals, decimals > 6 { Text(verbatim: decimals.formatted()).tag(Int?.some(decimals)) }
      } label: {
        Text("Decimal Places", tableName: "Database")
      }
      .accessibilityIdentifier(DatabaseAccessibilityID.numberDecimals)
      if let lookup = model.snapshot?.lookup {
        LabeledContent {
          Text(verbatim: ValueText(shown: lookup).string(for: Decimal(string: config.numberStyle == .percent ? "0.125" : "1234.5") ?? 1, as: NumberFormat(config)))
            .monospacedDigit()
        } label: {
          Text("Example", tableName: "Database")
        }
      }
    }
  }

  private func setStyle(_ style: NumberStyle) {
    model.configure(property) { config in
      config.numberStyle = style
      if style == .currency, config.currency == nil { config.currency = Currencies.own }
    }
  }
}

struct CurrencyPage: View {
  let model: DatabaseModel
  let snapshot: DatabaseSnapshot
  let property: PropertyID
  @Environment(PanelPath.self) private var path
  @State private var search = ""

  var body: some View {
    let chosen = snapshot.field(.property(property))?.config.currency
    ChoiceList(
      prompt: Text("Find a currency", tableName: "Database"), search: $search, items: Currencies.matching(search).map { .init(id: $0, name: Currencies.name($0), key: $0) },
      chosen: Set([chosen].compactMap(\.self)),
      choose: { code in
        model.configure(property) { $0.currency = code }
        path.pop()
      }, make: { _ in },
      label: { code in
        HStack(spacing: Spacing.space2) {
          Text(verbatim: code).shadowFont(.monoBody).foregroundStyle(ShadowColor.textSecondary)
          Text(verbatim: Currencies.name(code)).lineLimit(1)
        }
      })
  }
}

struct RelationSettings: View {
  let model: DatabaseModel
  let field: DatabaseField
  let property: PropertyID
  @Environment(PanelPath.self) private var path
  @State private var relation = ReadObserver<RelationInfo?>()

  var body: some View {
    let info = relation.state.value.flatMap(\.self)
    let other = info?.nearSide ?? info?.farSides.first
    Section {
      PanelLink(
        title: Text("Related Database", tableName: "Database"),
        value: info?.related.map { Text(verbatim: DatabaseWords.title(of: PageLabel(title: $0.title, icon: $0.icon))) } ?? Text("Choose…", tableName: "Database"),
        symbol: "tablecells", identifier: DatabaseAccessibilityID.relationDatabase
      ) { path.push(.relatedDatabase(property)) }
      Toggle(isOn: Binding(get: { field.config.limitsToOne }, set: { one in model.configure(property) { $0.limitsToOne = one } })) {
        Text("Only one row", tableName: "Database")
      }
      .accessibilityIdentifier(DatabaseAccessibilityID.relationOne)
    }
    .task(id: property) {
      let (workspace, property) = (model.services.workspace, property)
      await relation.run({ workspace.observe(DatabaseContext.kinds) { try RelationInfo.load(property, in: $0) } })
    }
    if let related = info?.related {
      Section {
        if let other {
          LabeledContent {
            Text(verbatim: other.name).lineLimit(1)
          } label: {
            Text("Other side", tableName: "Database")
          }
          PanelAction(title: Text("Separate the Two Sides", tableName: "Database"), symbol: "link.badge.minus", identifier: DatabaseAccessibilityID.relationSeparate) {
            model.configure { writes in try await writes.separateSides(of: property) }
          }
        } else {
          PanelAction(title: Text("Show in the Other Database Too", tableName: "Database"), symbol: "arrow.left.arrow.right", identifier: DatabaseAccessibilityID.relationTwoWay) {
            let name = DatabaseWords.title(of: model.snapshot.map { PageLabel(title: $0.page.title, icon: nil) })
            model.configure { writes in _ = try await writes.makeTwoWay(property, otherName: name) }
          }
        }
      } footer: {
        PanelNote(
          other == nil
            ? Text("Adds a property to \(DatabaseWords.title(of: PageLabel(title: related.title, icon: nil))) that shows the same links from its side.", tableName: "Database")
            : Text("Both properties show and change the same links. Separate, each keeps the links it shows now.", tableName: "Database"))
      }
    }
  }
}

/// Every database of the workspace with where it is, for choosing the other end of a relation.
nonisolated struct DatabaseChoices: Sendable, Equatable {
  struct Choice: Sendable, Equatable, Identifiable {
    let id: PageID
    let label: PageLabel
    let path: [String]
  }

  let choices: [Choice]

  static func load(in reads: IndexReads) throws(FolioError) -> DatabaseChoices {
    let pages = try QuickOpen.load(in: reads).matches(for: "", limit: .max).filter { $0.page.variant.known == .database }
    return DatabaseChoices(choices: pages.map { Choice(id: $0.id, label: PageLabel(title: $0.page.title, icon: $0.page.icon), path: $0.path.map(\.title)) })
  }
}

struct RelatedDatabasePage: View {
  let model: DatabaseModel
  let property: PropertyID
  @Environment(PanelPath.self) private var path
  @State private var databases = ReadObserver<DatabaseChoices>()
  @State private var search = ""

  var body: some View {
    let chosen = model.snapshot?.field(.property(property))?.config.relatedDatabase
    let choices = databases.state.value?.choices ?? []
    VStack(alignment: .leading, spacing: 0) {
      if chosen != nil {
        PanelNote(Text("Links into the present database stay stored and are back when you choose it again.", tableName: "Database")).padding(.horizontal, Spacing.space5)
      }
      ChoiceList(
        prompt: Text("Find a database", tableName: "Database"), search: $search,
        items: choices.filter { NewChoice.matches($0.label.title, search) }.map { .init(id: $0.id, name: DatabaseWords.title(of: $0.label), key: RowKey.make($0.id.uuid)) },
        chosen: Set([chosen].compactMap(\.self)), isLoading: databases.state.value == nil,
        choose: { database in
          if database != chosen { model.configure(property) { $0.relatedDatabase = database } }
          path.pop()
        }, make: { _ in }
      ) { id in
        if let choice = choices.first(where: { $0.id == id }) {
          HStack(spacing: Spacing.space2) {
            PageIconView(icon: choice.label.icon, variant: .database, side: Spacing.space5)
            VStack(alignment: .leading, spacing: 0) {
              Text(verbatim: DatabaseWords.title(of: choice.label)).lineLimit(1)
              if !choice.path.isEmpty {
                Text(verbatim: choice.path.joined(separator: " / ")).shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary).lineLimit(1).truncationMode(.head)
              }
            }
          }
          .padding(.vertical, Spacing.space1)
        }
      }
    }
    .task {
      let workspace = model.services.workspace
      await databases.run({ workspace.observe([.page]) { try DatabaseChoices.load(in: $0) } })
    }
  }
}

/// A rollup reads the rows of a relation, takes one property of each and makes one value of them.
struct RollupSettings: View {
  let model: DatabaseModel
  let snapshot: DatabaseSnapshot
  let field: DatabaseField
  let property: PropertyID
  @State private var related = ReadObserver<[PropertyRecord]>()

  private var relations: [DatabaseField] { snapshot.fields.filter { $0.form.type == .relation } }
  private var relation: DatabaseField? { relations.first { $0.key == field.config.rollupRelation.map(FieldKey.property) } }

  var body: some View {
    let config = field.config
    Section {
      if relations.isEmpty {
        PanelNote(Text("A rollup reads related rows. Add a relation to this database first.", tableName: "Database"))
      } else {
        Picker(selection: Binding(get: { relation == nil ? nil : config.rollupRelation }, set: setRelation)) {
          if relation == nil { Text("Choose…", tableName: "Database").tag(PropertyID?.none) }
          ForEach(relations) { choice in if case .property(let id) = choice.key { Text(verbatim: choice.name).tag(PropertyID?.some(id)) } }
        } label: {
          Text("Relation", tableName: "Database")
        }
        .accessibilityIdentifier(DatabaseAccessibilityID.rollupRelation)
      }
      if let relation, let database = relation.config.relatedDatabase {
        let properties = (related.state.value ?? []).filter { $0.type.known != nil && $0.id != property }
        Picker(selection: Binding(get: { config.rollupField ?? .title }, set: { setField($0, properties) })) {
          Text("Title", tableName: "Database").tag(FieldKey.title)
          ForEach(properties, id: \.id) { Text(verbatim: $0.name).tag(FieldKey.property($0.id)) }
          Text("Created", tableName: "Database").tag(FieldKey.created)
          Text("Edited", tableName: "Database").tag(FieldKey.edited)
          if case .property(let id)? = config.rollupField, !properties.contains(where: { $0.id == id }) {
            Text(related.state.value == nil ? "Loading" : "Deleted property", tableName: "Database").tag(FieldKey.property(id))
          }
        } label: {
          Text("Property", tableName: "Database")
        }
        .accessibilityIdentifier(DatabaseAccessibilityID.rollupField)
        .task(id: database) {
          let workspace = model.services.workspace
          await related.run({ workspace.observe([.property]) { try $0.properties(of: database) } })
        }
        Picker(selection: Binding(get: { config.rollupFunction }, set: { function in model.configure(property) { $0.rollupFunction = function } })) {
          let offered = RollupFunction.listing(for: Self.shape(of: config.rollupField, properties))
          ForEach(offered, id: \.self) { Text(DatabaseWords.name(of: $0)).tag($0) }
          if !offered.contains(config.rollupFunction) { Text(DatabaseWords.name(of: config.rollupFunction)).tag(config.rollupFunction) }
        } label: {
          Text("Calculate", tableName: "Database")
        }
        .accessibilityIdentifier(DatabaseAccessibilityID.rollupFunction)
      }
    }
  }

  private static func shape(of field: FieldKey?, _ properties: [PropertyRecord]) -> ValueShape {
    switch field {
    case .property(let id): properties.first { $0.id == id }?.type.known?.shape ?? .unknown
    case .created, .edited: .date
    case .tags: .tags
    case .title, nil: .text
    case .unknown: .unknown
    }
  }

  /// Another relation leads to another database, whose rows all have a title.
  private func setRelation(_ relation: PropertyID?) {
    guard let relation, relation != field.config.rollupRelation else { return }
    model.configure(property) { config in
      config.rollupRelation = relation
      config.rollupField = nil
      config.rollupFunction = .showAll
    }
  }

  private func setField(_ field: FieldKey, _ properties: [PropertyRecord]) {
    let offered = RollupFunction.listing(for: Self.shape(of: field, properties))
    model.configure(property) { config in
      config.rollupField = field == .title ? nil : field
      if !offered.contains(config.rollupFunction) { config.rollupFunction = .showAll }
    }
  }
}

nonisolated extension RollupFunction {
  /// A rollup can also show the values themselves, which the foot of a column cannot.
  static func listing(for shape: ValueShape) -> [RollupFunction] { [.showAll, .showUnique] + offered(for: shape).filter { $0 != .showAll && $0 != .showUnique } }
}
