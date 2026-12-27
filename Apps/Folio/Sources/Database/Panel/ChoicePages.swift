import FolioCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

/// The options of a property in their order; those of a status by the part of the work they stand for.
struct ChoicesPage: View {
  let model: DatabaseModel
  let snapshot: DatabaseSnapshot
  let property: PropertyID

  var body: some View {
    let options = snapshot.lookup.options(of: property)
    List {
      if snapshot.field(.property(property))?.form.type == .status {
        ForEach(StatusGroup.allCases, id: \.self) { group in
          Section {
            rows(options.filter { ($0.group ?? .todo) == group && !$0.hasUnknownGroup }, group)
          } header: {
            PanelHeading(Text(DatabaseWords.name(of: group)))
          }
        }
        let newer = options.filter(\.hasUnknownGroup)
        if !newer.isEmpty {
          Section {
            rows(newer, nil, isOpen: false)
          } header: {
            PanelHeading(Text(NewerVersion.name))
          }
        }
      } else {
        rows(options, nil)
      }
    }
    .listStyle(.plain)
    .scrollContentBackground(.hidden)
    .disabled(model.isLocked)
  }

  @ViewBuilder
  private func rows(_ options: [OptionRecord], _ group: StatusGroup?, isOpen: Bool = true) -> some View {
    let ids = options.map(\.id)
    ForEach(options) { option in
      ChoiceRow(model: model, option: option, property: property, ids: ids, showsDot: group != nil || !isOpen).panelRow()
    }
    .onMove { offsets, destination in
      // Within its group a last place is behind the last of the group, which is not the last of all.
      guard let move = ListStep.spot(moving: offsets, to: destination, in: ids), let last = ids.last else { return }
      model.configure { writes in try await writes.moveOption(move.id, to: move.spot == .last ? .after(last) : move.spot) }
    }
    if isOpen { NewOptionField(model: model, property: property, group: group).panelRow() }
  }
}

private struct ChoiceRow: View {
  let model: DatabaseModel
  let option: OptionRecord
  let property: PropertyID
  let ids: [OptionID]
  let showsDot: Bool
  @Environment(PanelPath.self) private var path

  var body: some View {
    let key = RowKey.make(option.id.uuid)
    HStack(spacing: Spacing.space1) {
      Button {
        path.push(.option(option.id, of: property))
      } label: {
        HStack {
          ColorChip(title: option.name, color: option.color, showsDot: showsDot)
          Spacer(minLength: Spacing.space2)
          Image(systemName: "chevron.forward").imageScale(.small).foregroundStyle(ShadowColor.textTertiary).accessibilityHidden(true)
        }
        .frame(minHeight: IconButton.side)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityIdentifier(DatabaseAccessibilityID.option(key))
      Menu {
        Group {
          MoveMenuItems(
            canMoveUp: ids.first != option.id, canMoveDown: ids.last != option.id, upIdentifier: DatabaseAccessibilityID.optionUp,
            downIdentifier: DatabaseAccessibilityID.optionDown
          ) { step in
            guard let spot = ListStep.spot(of: option.id, by: step, in: ids) else { return }
            model.configure { writes in try await writes.moveOption(option.id, to: spot) }
          }
          Button(role: .destructive) {
            model.deleteOption(option)
          } label: {
            Label(title: { Text("Delete", tableName: "Database") }, icon: { Image(systemName: "trash") })
          }
          .accessibilityIdentifier(DatabaseAccessibilityID.optionMenuDelete)
        }
        .shadowMenuContent()
      } label: {
        DatabaseMoreLabel(title: Text("Options for \(option.name)", tableName: "Database"))
      }
      .databaseMenu()
      .accessibilityIdentifier(DatabaseAccessibilityID.optionMenu(key))
    }
  }
}

/// Stays ready after each option, so that a whole list can be typed at once.
private struct NewOptionField: View {
  let model: DatabaseModel
  let property: PropertyID
  let group: StatusGroup?
  @State private var name = ""
  @FocusState private var isFocused: Bool

  var body: some View {
    HStack(spacing: Spacing.space2) {
      Image(systemName: "plus").foregroundStyle(ShadowColor.textSecondary).accessibilityHidden(true)
      TextField(text: $name, prompt: Text("New option", tableName: "Database").shadowPrompt()) { Text("New option", tableName: "Database") }
        .textFieldStyle(.plain)
        .focused($isFocused)
        .submitLabel(.done)
        .onSubmit(add)
        .accessibilityIdentifier(DatabaseAccessibilityID.optionNew(group?.rawValue ?? "all"))
    }
    .frame(minHeight: IconButton.side)
  }

  private func add() {
    let typed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !typed.isEmpty else { return }
    name = ""
    isFocused = true
    model.configure { writes in _ = try await writes.addOption(OptionDraft(typed, group: group), to: property) }
  }
}

struct OptionPage: View {
  let model: DatabaseModel
  let snapshot: DatabaseSnapshot
  let option: OptionID
  let property: PropertyID
  @Environment(PanelPath.self) private var path

  var body: some View {
    if let record = snapshot.lookup.option(option) {
      Form {
        Section {
          PanelNameField(title: Text("Name", tableName: "Database"), name: record.name, identifier: DatabaseAccessibilityID.optionName) { name in
            model.configure { writes in try await writes.renameOption(option, to: name) }
          }
          if snapshot.field(.property(property))?.form.type == .status {
            Picker(
              selection: Binding(record.group ?? .todo, isNewer: record.hasUnknownGroup) { group in
                model.configure { writes in try await writes.setStatusGroup(group, of: option) }
              }
            ) {
              StoredPick<StatusGroup>.line(record.hasUnknownGroup)
              ForEach(StatusGroup.allCases, id: \.self) { Text(DatabaseWords.name(of: $0)).tag(StoredPick.known($0)) }
            } label: {
              Text("Counts As", tableName: "Database")
            }
            .accessibilityIdentifier(DatabaseAccessibilityID.optionGroup)
          }
        } footer: {
          if record.hasUnknownGroup, snapshot.field(.property(property))?.form.type == .status {
            NewerNote(consequence: Text("Until then it counts as “\(String(localized: DatabaseWords.name(of: StatusGroup.todo)))”.", tableName: "Database"))
          }
        }
        Section {
          ColorPickerRow(
            selection: Binding {
              record.hasUnknownColor ? nil : record.color
            } set: { color in
              if let color { model.configure { writes in try await writes.recolorOption(option, color) } }
            }, allowsNone: false)
        } header: {
          PanelHeading(Text("Color", tableName: "Database"))
        } footer: {
          if record.hasUnknownColor { NewerNote(consequence: Text("Until then it shows in gray.", tableName: "Database")) }
        }
        Section {
          if snapshot.lookup.options(of: property).count > 1 {
            PanelAction(title: Text("Merge Into…", tableName: "Database"), symbol: "arrow.triangle.merge", identifier: DatabaseAccessibilityID.optionMerge) {
              path.push(.mergeOption(option, of: property))
            }
          }
          PanelAction(title: Text("Delete Option", tableName: "Database"), symbol: "trash", identifier: DatabaseAccessibilityID.optionDelete, role: .destructive) {
            model.deleteOption(record)
            path.leave(.option(option, of: property))
          }
        }
      }
      .panelForm()
      .disabled(model.isLocked)
    } else {
      Color.clear.onAppear { path.leave(.option(option, of: property)) }
    }
  }
}

/// Rows that have the one option get the other. That cannot be taken back, so it is asked in place.
struct MergeOptionPage: View {
  let model: DatabaseModel
  let snapshot: DatabaseSnapshot
  let option: OptionID
  let property: PropertyID
  @Environment(PanelPath.self) private var path
  @State private var search = ""
  @State private var target: OptionRecord?

  var body: some View {
    if let target {
      VStack(alignment: .leading, spacing: Spacing.space3) {
        PanelNote(
          Text("Every row with “\(snapshot.lookup.option(option)?.name ?? "")” gets “\(target.name)” instead. This can’t be undone.", tableName: "Database"))
        PanelAction(title: Text("Merge", tableName: "Database"), symbol: "arrow.triangle.merge", identifier: DatabaseAccessibilityID.mergeConfirm, role: .destructive) {
          model.configure { writes in try await writes.mergeOptions([option], into: target.id) }
          path.leave(.option(option, of: property))
        }
        PanelAction(title: Text("Cancel", tableName: "Database"), symbol: "xmark", identifier: DatabaseAccessibilityID.mergeCancel) { self.target = nil }
        Spacer(minLength: 0)
      }
      .padding(Spacing.space5)
    } else {
      let others = snapshot.lookup.options(of: property).filter { $0.id != option }
      let showsDot = snapshot.field(.property(property))?.form.type == .status
      ChoiceList(
        prompt: Text("Find an option", tableName: "Database"), search: $search,
        items: others.filter { NewChoice.matches($0.name, search) }.map { .init(id: $0.id, name: $0.name, key: RowKey.make($0.id.uuid)) }, chosen: [],
        choose: { id in target = others.first { $0.id == id } }, make: { _ in },
        label: { id in if let other = others.first(where: { $0.id == id }) { ColorChip(title: other.name, color: other.color, showsDot: showsDot) } })
    }
  }
}

/// The templates rows of this database can start from.
struct RowTemplatesPage: View {
  let model: DatabaseModel
  @State private var templates = ReadObserver<RowTemplates>()
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    let list = templates.state.value
    Form {
      Section {
        if let list, list.templates.isEmpty {
          PanelNote(
            Text("A row template gives new rows a start: values, text, tasks. Name one to make it, then fill it in on its page.", tableName: "Database"))
        }
        ForEach(list?.templates ?? []) { template in row(template, isDefault: template.id == list?.defaultTemplate) }
        NewTemplateField(model: model) { template in
          dismiss()
          model.window.navigator.push(.template(template))
        }
      }
      if let list, !list.templates.isEmpty {
        Section {
          Picker(selection: Binding(get: { list.defaultTemplate }, set: setDefault)) {
            Text("Empty Row", tableName: "Database").tag(TemplateID?.none)
            ForEach(list.templates) { Text(verbatim: $0.name).tag(TemplateID?.some($0.id)) }
          } label: {
            Text("New rows start with", tableName: "Database")
          }
          .accessibilityIdentifier(DatabaseAccessibilityID.templateDefault)
        }
      }
    }
    .panelForm()
    .task {
      let (workspace, database) = (model.services.workspace, model.database)
      await templates.run({ workspace.observe([.template, .page]) { try RowTemplates.load(for: database, in: $0) } })
    }
  }

  private func row(_ template: TemplateSummary, isDefault: Bool) -> some View {
    Button {
      dismiss()
      model.window.navigator.push(.template(template.id))
    } label: {
      HStack(spacing: Spacing.space2) {
        PageIconView(icon: template.icon, variant: .page, side: Spacing.space5)
        Text(verbatim: template.name).lineLimit(1)
        Spacer(minLength: Spacing.space2)
        if isDefault { Text("Default", tableName: "Database").foregroundStyle(ShadowColor.textSecondary) }
        Image(systemName: "chevron.forward").imageScale(.small).foregroundStyle(ShadowColor.textTertiary).accessibilityHidden(true)
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier(DatabaseAccessibilityID.template(RowKey.make(template.id.uuid)))
  }

  private func setDefault(_ template: TemplateID?) {
    let (workspace, database) = (model.services.workspace, model.database)
    model.window.perform(DatabaseErrors.headline) { try await TemplateWrites(workspace).setDefault(template, forRowsOf: database) }
  }
}

private struct NewTemplateField: View {
  let model: DatabaseModel
  let onMade: (TemplateID) -> Void
  @State private var name = ""

  var body: some View {
    HStack(spacing: Spacing.space2) {
      Image(systemName: "plus").foregroundStyle(ShadowColor.textSecondary).accessibilityHidden(true)
      TextField(text: $name, prompt: Text("Name a new template", tableName: "Database").shadowPrompt()) { Text("Name a new template", tableName: "Database") }
        .labelsHidden()
        .multilineTextAlignment(.leading)
        .textFieldStyle(.plain)
        .submitLabel(.done)
        .onSubmit(add)
        .accessibilityIdentifier(DatabaseAccessibilityID.templateNew)
    }
  }

  private func add() {
    let typed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !typed.isEmpty else { return }
    name = ""
    let (workspace, database) = (model.services.workspace, model.database)
    model.window.perform(DatabaseErrors.headline) { onMade(try await TemplateWrites(workspace).create(.page, named: typed, for: database).id) }
  }
}
