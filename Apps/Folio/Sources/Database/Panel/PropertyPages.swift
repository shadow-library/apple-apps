import FolioCore
import Foundation
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

/// The properties of the view: which show, in what order, and a way into each.
struct PropertiesPage: View {
  let model: DatabaseModel
  let snapshot: DatabaseSnapshot
  @Environment(PanelPath.self) private var path

  var body: some View {
    let keys = snapshot.fields.map(\.key)
    List {
      ForEach(snapshot.fields) { field in
        row(field, in: keys).panelRow()
      }
      .onMove { offsets, destination in
        guard let move = ListStep.spot(moving: offsets, to: destination, in: keys) else { return }
        model.moveColumn(move.id, to: move.spot)
      }
      .moveDisabled(model.isLocked)
      if NewerParts(of: model.view ?? snapshot.view).parts.contains(.properties) { NewerNote().padding(.vertical, Spacing.space2).panelRow() }
      if !model.isLocked { actions.panelRow() }
    }
    .listStyle(.plain)
    .scrollContentBackground(.hidden)
  }

  private func row(_ field: DatabaseField, in keys: [FieldKey]) -> some View {
    let name = DatabaseWords.name(of: field)
    let key = RowKey.make(field.key.text)
    return HStack(spacing: Spacing.space1) {
      Button {
        path.push(.field(field.key))
      } label: {
        HStack(spacing: Spacing.space2) {
          Image(systemName: DatabaseWords.symbol(of: field.form)).foregroundStyle(ShadowColor.textSecondary).frame(width: Spacing.space5).accessibilityHidden(true)
          Text(verbatim: name).lineLimit(1).foregroundStyle(field.isVisible ? ShadowColor.textPrimary : ShadowColor.textSecondary)
          Spacer(minLength: 0)
        }
        .frame(minHeight: IconButton.side)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityIdentifier(DatabaseAccessibilityID.property(key))
      if !model.isLocked {
        Menu {
          MoveMenuItems(
            canMoveUp: keys.first != field.key, canMoveDown: keys.last != field.key, upIdentifier: DatabaseAccessibilityID.propertyUp,
            downIdentifier: DatabaseAccessibilityID.propertyDown
          ) { step in if let spot = ListStep.spot(of: field.key, by: step, in: keys) { model.moveColumn(field.key, to: spot) } }
          .shadowMenuContent()
        } label: {
          DatabaseMoreLabel(title: Text("Options for \(name)", tableName: "Database"))
        }
        .databaseMenu()
        .accessibilityIdentifier(DatabaseAccessibilityID.propertyMenu(key))
      }
      if field.key != .title {
        IconButton(
          title: field.isVisible ? Text("Hide \(name)", tableName: "Database") : Text("Show \(name)", tableName: "Database"), systemImage: field.isVisible ? "eye" : "eye.slash",
          identifier: DatabaseAccessibilityID.propertyVisible(key)
        ) {
          model.setColumns([field.key], visible: !field.isVisible)
        }
        .foregroundStyle(field.isVisible ? ShadowColor.accentText : ShadowColor.textTertiary)
        .disabled(model.isLocked)
      }
    }
  }

  private var actions: some View {
    VStack(alignment: .leading, spacing: 0) {
      PanelAction(title: Text("New Property", tableName: "Database"), symbol: "plus", identifier: DatabaseAccessibilityID.propertyNew) { path.push(.newProperty) }
        .frame(minHeight: IconButton.side)
      let hidden = snapshot.fields.filter { !$0.isVisible }.map(\.key)
      if hidden.isEmpty {
        PanelAction(title: Text("Hide All", tableName: "Database"), symbol: "eye.slash", identifier: DatabaseAccessibilityID.propertiesAll) {
          model.setColumns(snapshot.fields.map(\.key).filter { $0 != .title }, visible: false)
        }
        .frame(minHeight: IconButton.side)
      } else {
        PanelAction(title: Text("Show All", tableName: "Database"), symbol: "eye", identifier: DatabaseAccessibilityID.propertiesAll) {
          model.setColumns(hidden, visible: true)
        }
        .frame(minHeight: IconButton.side)
      }
    }
  }
}

/// A name and a type. The property is there as soon as its type is chosen, with the page of its settings.
struct NewPropertyPage: View {
  let model: DatabaseModel
  let snapshot: DatabaseSnapshot
  @Environment(PanelPath.self) private var path
  @State private var name = ""
  @State private var isAdding = false
  @FocusState private var isFocused: Bool

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: Spacing.space2) {
        TextField(text: $name, prompt: Text("Name", tableName: "Database").shadowPrompt()) { Text("Name", tableName: "Database") }
          .focused($isFocused)
          .submitLabel(.done)
          .shadowField(isFocused: isFocused, identifier: DatabaseAccessibilityID.newPropertyName)
        TypeList(selection: nil, choose: add)
      }
      .padding(Spacing.space4)
    }
    .disabled(isAdding || model.isLocked)
    .onAppear { isFocused = true }
  }

  private func add(_ type: PropertyType) {
    let typed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    let taken = snapshot.fields.map(\.name)
    let draft = PropertyDraft(
      typed.isEmpty ? PropertyDraft.freeName(String(localized: DatabaseWords.name(of: type)), among: taken) : typed, type,
      config: type == .number ? DatabaseDefaults.number : PropertyConfig(), options: type == .status ? DatabaseDefaults.statuses : [])
    isAdding = true
    model.configure { [database = model.database, view = model.view?.id] writes in
      defer { isAdding = false }
      let property = try await writes.addProperty(draft, to: database, in: view)
      path.replace(with: .field(.property(property)))
      if type == .relation { path.push(.relatedDatabase(property)) }
      if type == .formula { path.push(.formula(property)) }
    }
  }
}

/// Every type with what it is for.
struct TypeList: View {
  let selection: PropertyType?
  let choose: (PropertyType) -> Void

  var body: some View {
    VStack(spacing: 0) {
      ForEach(PropertyType.allCases, id: \.self) { type in
        let isSelected = type == selection
        Button {
          choose(type)
        } label: {
          HStack(spacing: Spacing.space3) {
            Image(systemName: DatabaseWords.symbol(of: type)).foregroundStyle(ShadowColor.textSecondary).frame(width: Spacing.space5)
            VStack(alignment: .leading, spacing: 0) {
              Text(DatabaseWords.name(of: type)).foregroundStyle(ShadowColor.textPrimary)
              Text(DatabaseWords.summary(of: type)).shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary)
            }
            Spacer(minLength: 0)
            if isSelected { Image(systemName: "checkmark").foregroundStyle(ShadowColor.accentText) }
          }
          .padding(.vertical, Spacing.space1)
          .choiceRow(isHighlighted: false)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier(DatabaseAccessibilityID.type(type.rawValue))
      }
    }
  }
}

/// One property: its name, its type with what belongs to it, and how the view shows it.
struct FieldPage: View {
  let model: DatabaseModel
  let snapshot: DatabaseSnapshot
  let key: FieldKey
  @Environment(PanelPath.self) private var path
  @Environment(\.isWithoutView) private var isWithoutView

  var body: some View {
    if let field = snapshot.field(key) {
      Form {
        if case .property(let id) = key {
          Section {
            PanelNameField(title: Text("Name", tableName: "Database"), name: field.name, identifier: DatabaseAccessibilityID.propertyName) { name in
              model.configure { writes in try await writes.renameProperty(id, to: name) }
            }
            .id(id)
            typeLink(field, id)
          }
          if case .type(let type) = field.form { PropertySettings(model: model, snapshot: snapshot, field: field, property: id, type: type) }
        }
        if !isWithoutView { inView(field) }
        if case .property(let id) = key { PropertyActions(model: model, field: field, property: id) }
      }
      .panelForm()
      .disabled(model.isLocked)
    } else {
      // One that was just made is not loaded yet; one that was deleted stays away.
      ShadowLoading(Text("Loading", tableName: "Database"))
        .task {
          try? await Task.sleep(for: .seconds(2))
          if !Task.isCancelled { path.leave(.field(key)) }
        }
    }
  }

  @ViewBuilder
  private func typeLink(_ field: DatabaseField, _ id: PropertyID) -> some View {
    if case .type(let type) = field.form {
      PanelLink(
        title: Text("Type", tableName: "Database"), value: Text(DatabaseWords.name(of: type)), symbol: DatabaseWords.symbol(of: type),
        identifier: DatabaseAccessibilityID.propertyType
      ) { path.push(.type(id)) }
    } else {
      NewerNote(consequence: Text("Until then its values can’t be shown or changed.", tableName: "Database"))
    }
  }

  private func inView(_ field: DatabaseField) -> some View {
    let options = (model.view ?? snapshot.view).options
    let isNewer = options.hasUnknownCalculation(of: key)
    return Section {
      if key != .title {
        Toggle(isOn: Binding(get: { field.isVisible }, set: { model.setColumns([key], visible: $0) })) { Text("Show in This View", tableName: "Database") }
          .accessibilityIdentifier(DatabaseAccessibilityID.propertyShown)
      }
      if snapshot.layout.calculates {
        Picker(selection: Binding(options.calculations[key], isNewer: isNewer) { model.setCalculation($0, of: key) }) {
          StoredPick<RollupFunction?>.line(isNewer)
          Text("None", tableName: "Database").tag(StoredPick<RollupFunction?>.known(nil))
          ForEach(RollupFunction.offered(for: field.shape), id: \.self) { Text(DatabaseWords.name(of: $0)).tag(StoredPick<RollupFunction?>.known($0)) }
        } label: {
          Text("Calculate", tableName: "Database")
        }
        .accessibilityIdentifier(DatabaseAccessibilityID.propertyCalculation)
      }
      if snapshot.layout == .table, (model.view ?? snapshot.view).columns.contains(where: { $0.field == key && $0.width != nil }) {
        PanelAction(title: Text("Reset Width", tableName: "Database"), symbol: "arrow.left.and.right", identifier: DatabaseAccessibilityID.propertyWidth) {
          guard let view = model.view?.id else { return }
          model.configure { writes in try await writes.setWidth(nil, of: key, in: view) }
        }
      }
    } header: {
      PanelHeading(Text("In this view", tableName: "Database"))
    } footer: {
      if isNewer, snapshot.layout.calculates { NewerNote() }
    }
  }
}

/// Copying and deleting a property. A two-way relation asks about its other side first, in place, since a question over a popover would close it on the Mac.
struct PropertyActions: View {
  let model: DatabaseModel
  let field: DatabaseField
  let property: PropertyID
  @Environment(PanelPath.self) private var path
  @State private var isAsking = false
  @State private var relation = ReadObserver<RelationInfo?>()

  var body: some View {
    let info = relation.state.value.flatMap(\.self)
    let others = (info?.nearSide.map { [$0] } ?? []) + (info?.farSides ?? [])
    Section {
      if case .type = field.form {
        PanelAction(title: Text("Duplicate Property", tableName: "Database"), symbol: "plus.square.on.square", identifier: DatabaseAccessibilityID.propertyDuplicate) {
          model.configure { [view = model.view?.id] writes in
            let copy = try await writes.duplicateProperty(property, in: view)
            path.replace(with: .field(.property(copy)))
          }
        }
      }
      if isAsking, let other = others.first {
        let related = DatabaseWords.title(of: info?.related.map { PageLabel(title: $0.title) })
        PanelNote(
          Text("“\(DatabaseWords.name(of: field))” is one side of a relation. The other side is “\(other.name)” in “\(related)”.", tableName: "Database"))
        PanelAction(title: Text("Delete Both Sides", tableName: "Database"), symbol: "trash", identifier: DatabaseAccessibilityID.propertyDeleteBoth, role: .destructive) {
          delete(withOtherSide: true)
        }
        PanelAction(title: Text("Delete This Side", tableName: "Database"), symbol: "trash", identifier: DatabaseAccessibilityID.propertyDeleteOne, role: .destructive) {
          delete(withOtherSide: false)
        }
        PanelAction(title: Text("Cancel", tableName: "Database"), symbol: "xmark", identifier: DatabaseAccessibilityID.propertyDeleteCancel) { isAsking = false }
      } else {
        PanelAction(title: Text("Delete Property", tableName: "Database"), symbol: "trash", identifier: DatabaseAccessibilityID.propertyDelete, role: .destructive) {
          if others.isEmpty { delete(withOtherSide: false) } else { isAsking = true }
        }
      }
    }
    .task(id: field.form.type == .relation) {
      guard field.form.type == .relation else { return }
      let (workspace, property) = (model.services.workspace, property)
      await relation.run({ workspace.observe(DatabaseContext.kinds) { try RelationInfo.load(property, in: $0) } })
    }
  }

  private func delete(withOtherSide: Bool) {
    model.deleteProperty(property, named: DatabaseWords.name(of: field), withOtherSide: withOtherSide)
    path.leave(.field(.property(property)))
  }
}

/// Changes the type. Nothing stored changes with it, so the way back is always open.
struct PropertyTypePage: View {
  let model: DatabaseModel
  let snapshot: DatabaseSnapshot
  let property: PropertyID
  @Environment(PanelPath.self) private var path
  @State private var asking: OptionSuggestions?
  @State private var wanted: PropertyType?

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: Spacing.space3) {
        if let asking, let wanted {
          PanelNote(Text("\(asking.names.count + asking.omitted) different values are in this property.", tableName: "Database"))
          ShadowFlowLayout(spacing: Spacing.space1, lineSpacing: Spacing.space1) {
            ForEach(asking.names.prefix(12), id: \.self) { ColorChip(title: $0, color: nil) }
          }
          PanelAction(
            title: Text("Create \(asking.names.count) Options", tableName: "Database"), symbol: "plus", identifier: DatabaseAccessibilityID.typeMakeOptions
          ) { change(to: wanted, makingOptions: true) }
          PanelAction(title: Text("Change the Type Only", tableName: "Database"), symbol: "arrow.right", identifier: DatabaseAccessibilityID.typeOnly) {
            change(to: wanted, makingOptions: false)
          }
          PanelAction(title: Text("Cancel", tableName: "Database"), symbol: "xmark", identifier: DatabaseAccessibilityID.typeCancel) { self.asking = nil }
        } else {
          PanelNote(
            Text("Values stay as they are. What doesn’t fit the new type is out of sight, and is back when you change the type back.", tableName: "Database"))
          TypeList(selection: snapshot.field(.property(property))?.form.type, choose: choose)
        }
      }
      .padding(Spacing.space4)
    }
    .disabled(model.isLocked)
  }

  private func choose(_ type: PropertyType) {
    guard type != snapshot.field(.property(property))?.form.type else { return path.pop() }
    guard type.hasOptions else { return change(to: type, makingOptions: false) }
    let (workspace, property) = (model.services.workspace, property)
    model.window.perform(DatabaseErrors.headline) {
      let found = try await workspace.read { try OptionSuggestions.load(for: property, as: type, in: $0) }
      guard let found, !found.names.isEmpty else { return change(to: type, makingOptions: false) }
      wanted = type
      asking = found
    }
  }

  private func change(to type: PropertyType, makingOptions: Bool) {
    let property = property
    model.configure { writes in
      try await writes.changeType(of: property, to: type, makingOptions: makingOptions, statuses: DatabaseDefaults.statuses)
      path.leave(.type(property))
      if type == .relation, snapshot.field(.property(property))?.config.relatedDatabase == nil { path.push(.relatedDatabase(property)) }
      if type == .formula, snapshot.field(.property(property))?.config.formula.isEmpty == true { path.push(.formula(property)) }
    }
  }
}
