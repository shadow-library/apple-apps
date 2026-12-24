import Accessibility
import Foundation
import Observation
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

/// What every Money form shows around its fields.
struct MoneyFormState {
  let discardTitle: Text
  let hasChanges: Bool
  let isSaving: Bool
  let canSave: Bool
  let failure: PresentedError?
  let cancelIdentifier: String
  let saveIdentifier: String
}

/// A form's failed save, which `moneyForm` scrolls to, since the keyboard can leave the first row under the bar.
struct MoneyFormFailure: View {
  fileprivate static let anchor = "money-form-failure"

  let failure: PresentedError?
  let identifier: String

  var body: some View {
    if let failure {
      Section { ShadowValidationMessage(failure.text, identifier: identifier).id(Self.anchor) }
    }
  }
}

extension View {
  /// Cancel and Save, the discard question on Cancel and on a move to another section, and the way to a failure. `save` says whether the form is done.
  func moneyForm(_ state: MoneyFormState, save: @escaping @MainActor () async -> Bool) -> some View {
    modifier(MoneyFormChrome(state: state, save: save))
  }
}

/// Brings a section of the form around it into view by its anchor.
@MainActor
@Observable
final class MoneyFormScroller {
  fileprivate struct Target: Equatable {
    let anchor: String
    let point: UnitPoint
  }

  fileprivate var target: Target?

  func scroll(to anchor: String, at point: UnitPoint = .top) {
    target = Target(anchor: anchor, point: point)
  }
}

private struct MoneyFormChrome: ViewModifier {
  let state: MoneyFormState
  let save: @MainActor () async -> Bool
  @State private var dismissGuard = ShadowDismissGuard()
  @State private var form = UUID()
  @State private var scroller = MoneyFormScroller()
  @Environment(\.dismiss) private var dismiss
  @Environment(AccrueNavigator.self) private var navigator: AccrueNavigator?

  func body(content: Content) -> some View {
    ScrollViewReader { scroll in
      content
        .formStyle(.grouped)
        .disabled(state.isSaving)
        .environment(scroller)
        .onChange(of: scroller.target) { _, target in
          guard let target else { return }
          withAnimation { scroll.scrollTo(target.anchor, anchor: target.point) }
          scroller.target = nil
        }
        .onChange(of: state.failure) { _, failure in
          guard let failure else { return }
          withAnimation { scroll.scrollTo(MoneyFormFailure.anchor, anchor: .top) }
          AccessibilityNotification.Announcement(failure.headline).post()
        }
    }
    .toolbar {
      ToolbarItem(placement: .cancellationAction) { cancelButton }
      ToolbarItem(placement: .confirmationAction) {
        Button {
          Task { if await save() { dismiss() } }
        } label: {
          Text("Save", tableName: "Money")
        }
        .disabled(!state.canSave)
        .keyboardShortcut(.defaultAction)
        .accessibilityIdentifier(state.saveIdentifier)
      }
    }
    .navigationBarBackButtonHidden()
    .onChange(of: state.hasChanges, initial: true) { _, hasChanges in
      dismissGuard.hasUnsavedChanges = hasChanges
      navigator?.setUnsaved(hasChanges, form: form)
    }
    .onChange(of: state.isSaving) { _, isSaving in dismissGuard.isBusy = isSaving }
    .onChange(of: navigator?.leaveRequests) { _ = dismissGuard.requestDismiss() }
    .onAppear { navigator?.setUnsaved(state.hasChanges, form: form) }
    .onDisappear { navigator?.setUnsaved(false, form: form) }
  }

  private var cancelButton: some View {
    Button {
      navigator?.dropHeldMove()
      if dismissGuard.requestDismiss() { dismiss() }
    } label: {
      Text("Cancel", tableName: "Money")
    }
    .shadowBarItem()
    .keyboardShortcut(.cancelAction)
    .accessibilityIdentifier(state.cancelIdentifier)
    .shadowDismissGuard(
      $dismissGuard, title: state.discardTitle, discardTitle: Text("Discard", tableName: "Money"), keepEditingTitle: Text("Keep Editing", tableName: "Money"),
      discardIdentifier: MoneyAccessibilityID.formDiscard, keepEditingIdentifier: MoneyAccessibilityID.formKeepEditing
    ) {
      if navigator?.leaveForm() != true { dismiss() }
    }
  }
}
