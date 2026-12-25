import AccrueCore
import Foundation
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

struct ExpensePresetsView: View {
  @State private var model: ExpensePresetsModel

  init(context: AccrueScreenContext) {
    _model = State(initialValue: ExpensePresetsModel(context: context))
  }

  var body: some View {
    MoneyLoadState(model.presets.state) { entries in
      if entries.isEmpty {
        ShadowContentUnavailable(
          Text("No presets yet", tableName: "Money"), systemImage: "bolt.circle",
          message: Text("Save an expense you log often as a preset to log it in one tap.", tableName: "Money"), identifier: MoneyAccessibilityID.presetsEmpty
        ) {
          NavigationLink(value: AccrueRoute.money(.newPreset)) { Text("New Preset", tableName: "Money") }
            .buttonStyle(.shadowFilled)
            .accessibilityIdentifier(MoneyAccessibilityID.presetsAddEmpty)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
      } else {
        ExpensePresetsList(model: model, entries: entries)
      }
    }
    .navigationTitle(Text("Presets", tableName: "Money"))
    .toolbar {
      ToolbarItem {
        NavigationLink(value: AccrueRoute.money(.newPreset)) {
          Label(title: { Text("New Preset", tableName: "Money") }, icon: { Image(systemName: "plus") })
        }
        .disabled(!model.canAdd)
        .shadowBarItem()
        .accessibilityIdentifier(MoneyAccessibilityID.presetsAdd)
      }
      #if os(iOS)
        if !(model.presets.state.value?.isEmpty ?? true) {
          ToolbarItem {
            EditButton().accessibilityIdentifier(MoneyAccessibilityID.presetsEditMode)
          }
        }
      #endif
    }
    .shadowScreen(.pushed)
    .sectionTask { [model] in await model.run() }
  }
}

private struct ExpensePresetsList: View {
  let model: ExpensePresetsModel
  let entries: [ExpensePresetEntry]

  var body: some View {
    List {
      if let failure = model.failure {
        Section { MoneyFailureMessage(failure: failure, identifier: MoneyAccessibilityID.presetsFailure) }
      }
      Section {
        ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
          ExpensePresetItem(model: model, entry: entry, index: index, count: entries.count)
        }
        .onMove { sources, destination in Task { await model.move(from: sources, to: destination) } }
      } footer: {
        if !model.canAdd {
          Text("Shadow Accrue keeps up to \(ExpensePresetEdits.maximumPresets) presets.", tableName: "Money").listFooter().accessibilityIdentifier(
            MoneyAccessibilityID.presetsLimit)
        }
      }
    }
    .disabled(model.isWriting)
  }
}

private struct ExpensePresetItem: View {
  let model: ExpensePresetsModel
  let entry: ExpensePresetEntry
  let index: Int
  let count: Int
  @State private var isConfirmingDelete = false

  var body: some View {
    ExpensePresetRow(entry: entry)
      .contextMenu { actions.shadowMenuContent() }
      .accessibilityActions { actions }
      .swipeActions(edge: .trailing) {
        // A destructive role removes the row at once, and the question attached to it with it.
        Button {
          isConfirmingDelete = true
        } label: {
          Text("Delete Preset", tableName: "Money")
        }
        .tint(ShadowColor.dangerSolid)
        .accessibilityIdentifier(MoneyAccessibilityID.presetRowSwipeDelete(entry.id))
      }
      .deletePresetDialog(entry.preset.name, isPresented: $isConfirmingDelete) { await model.delete(entry.id) }
  }

  @ViewBuilder
  private var actions: some View {
    if index > 0 {
      Button {
        Task { await model.move(from: [index], to: index - 1) }
      } label: {
        Label(title: { Text("Move Up", tableName: "Money") }, icon: { Image(systemName: "arrow.up") })
      }
      .accessibilityIdentifier(MoneyAccessibilityID.presetRowMoveUp(entry.id))
    }
    if index + 1 < count {
      Button {
        Task { await model.move(from: [index], to: index + 2) }
      } label: {
        Label(title: { Text("Move Down", tableName: "Money") }, icon: { Image(systemName: "arrow.down") })
      }
      .accessibilityIdentifier(MoneyAccessibilityID.presetRowMoveDown(entry.id))
    }
    Button(role: .destructive) {
      isConfirmingDelete = true
    } label: {
      Label(title: { Text("Delete Preset", tableName: "Money") }, icon: { Image(systemName: "trash") })
    }
    .accessibilityIdentifier(MoneyAccessibilityID.presetRowDelete(entry.id))
  }
}

extension View {
  func deletePresetDialog(_ name: String, isPresented: Binding<Bool>, delete: @escaping () async -> Void) -> some View {
    shadowConfirmationDialog(Text("Delete this preset?", tableName: "Money"), isPresented: isPresented, titleVisibility: .visible) {
      Button(role: .destructive) {
        Task { await delete() }
      } label: {
        Text("Delete Preset", tableName: "Money")
      }
      .shadowDestructiveDialogAction()
      .accessibilityIdentifier(MoneyAccessibilityID.presetsDeleteConfirm)
      Button(role: .cancel) {
      } label: {
        Text("Cancel", tableName: "Money")
      }
      .shadowDialogCancelAction()
      .accessibilityIdentifier(MoneyAccessibilityID.presetsDeleteCancel)
    } message: {
      Text("Expenses already logged from \(name) stay as they are.", tableName: "Money")
    }
  }
}

private struct ExpensePresetRow: View {
  let entry: ExpensePresetEntry
  @Environment(\.locale) private var locale

  var body: some View {
    let preset = entry.preset
    NavigationLink(value: AccrueRoute.money(.preset(preset.id))) {
      ShadowListRow(title: Text(verbatim: preset.name), subtitle: Text(verbatim: subtitle)) {
        ShadowSymbolTile(systemImage: MoneyLabels.categorySymbol(preset.category))
      } trailing: {
        Text(verbatim: price).shadowFont(.body).monospacedDigit()
      }
    }
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(.isButton)
    .accessibilityIdentifier(MoneyAccessibilityID.presetRow(preset.id))
  }

  private var price: String {
    let preset = entry.preset
    let amount = MoneyText.formatted(preset.unitMinor, preset.currency, locale: locale)
    return preset.tap == .known(.asksQuantity) ? String(localized: "\(amount) each", table: "Money") : amount
  }

  private var subtitle: String {
    let preset = entry.preset
    return [MoneyLabels.categoryName(preset.category, label: entry.categoryLabel), preset.merchant].compactMap(\.self).joined(separator: " · ")
  }
}
