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
            .buttonStyle(.borderedProminent)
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
    .task { await model.run() }
  }
}

private struct ExpensePresetsList: View {
  let model: ExpensePresetsModel
  let entries: [ExpensePresetEntry]
  @State private var deleting: ExpensePresetEntry?

  var body: some View {
    List {
      if let failure = model.failure {
        Section { MoneyFailureMessage(failure: failure, identifier: MoneyAccessibilityID.presetsFailure) }
      }
      Section {
        ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
          ExpensePresetRow(entry: entry)
            .contextMenu { actions(index, entry) }
            .accessibilityActions { actions(index, entry) }
            .swipeActions(edge: .trailing) {
              Button(role: .destructive) {
                deleting = entry
              } label: {
                Text("Delete Preset", tableName: "Money")
              }
              .accessibilityIdentifier(MoneyAccessibilityID.presetRowSwipeDelete(entry.id))
            }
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
    .confirmationDialog(
      Text("Delete this preset?", tableName: "Money"), isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible,
      presenting: deleting
    ) { entry in
      Button(role: .destructive) {
        Task { await model.delete(entry.id) }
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
    } message: { entry in
      Text("Expenses already logged from \(entry.preset.name) stay as they are.", tableName: "Money")
    }
  }

  @ViewBuilder
  private func actions(_ index: Int, _ entry: ExpensePresetEntry) -> some View {
    if index > 0 {
      Button {
        Task { await model.move(from: [index], to: index - 1) }
      } label: {
        Label(title: { Text("Move Up", tableName: "Money") }, icon: { Image(systemName: "arrow.up") })
      }
      .accessibilityIdentifier(MoneyAccessibilityID.presetRowMoveUp(entry.id))
    }
    if index + 1 < entries.count {
      Button {
        Task { await model.move(from: [index], to: index + 2) }
      } label: {
        Label(title: { Text("Move Down", tableName: "Money") }, icon: { Image(systemName: "arrow.down") })
      }
      .accessibilityIdentifier(MoneyAccessibilityID.presetRowMoveDown(entry.id))
    }
    Button(role: .destructive) {
      deleting = entry
    } label: {
      Text("Delete Preset", tableName: "Money")
    }
    .accessibilityIdentifier(MoneyAccessibilityID.presetRowDelete(entry.id))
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
    return [MoneyLabels.categoryName(preset.category), preset.merchant].compactMap(\.self).joined(separator: " · ")
  }
}
