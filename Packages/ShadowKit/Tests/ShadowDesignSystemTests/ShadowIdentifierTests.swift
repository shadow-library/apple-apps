import SwiftUI
import Testing

@testable import ShadowDesignSystem

@Suite("Identifier derivation")
struct ShadowIdentifierTests {
  @Test("should derive each child identifier from its parent with a dotted suffix")
  func derivesChildren() {
    #expect(ShadowIdentifier.child("memoir.today.callout", .dismiss) == "memoir.today.callout.dismiss")
    #expect(ShadowIdentifier.child("memoir.today.tag", .remove) == "memoir.today.tag.remove")
  }

  @Test("should derive no identifier when the parent has none")
  func derivesNothingWithoutParent() {
    for part in ShadowIdentifier.Part.allCases { #expect(ShadowIdentifier.child(nil, part) == nil) }
  }

  @Test("should give every child part a distinct suffix")
  func distinctSuffixes() {
    let derived = ShadowIdentifier.Part.allCases.compactMap { ShadowIdentifier.child("id", $0) }
    #expect(Set(derived).count == ShadowIdentifier.Part.allCases.count)
  }

  @MainActor
  @Test("should keep the sheet confirm fallback when no identifier is passed and use the given one otherwise")
  func sheetConfirmIdentifier() {
    #expect(ShadowSheetConfirm("Save") {}.identifier == ShadowSheetConfirm.accessibilityIdentifier)
    #expect(ShadowSheetConfirm("Save", identifier: "form.save") {}.identifier == "form.save")
  }

  @MainActor
  @Test("should leave the sheet cancel and toast action without an identifier by default")
  func defaultsStayNil() {
    #expect(ShadowSheetCancel("Cancel") {}.identifier == nil)
    #expect(ShadowSheetCancel("Cancel", identifier: "form.cancel") {}.identifier == "form.cancel")
    #expect(ShadowToastButton("Undo") {}.identifier == nil)
    #expect(ShadowToastButton("Undo", identifier: "toast.undo") {}.identifier == "toast.undo")
  }
}
