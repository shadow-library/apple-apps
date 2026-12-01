import SwiftUI
import Testing

@testable import ShadowDesignSystem

@Suite("Sheet dismiss guard")
struct ShadowDismissGuardTests {
  @Test("should dismiss straight away without unsaved changes")
  func clean() {
    var guardState = ShadowDismissGuard()
    #expect(guardState.allowsInteractiveDismiss)
    let dismissed = guardState.requestDismiss()
    #expect(dismissed)
    #expect(!guardState.isConfirmingDiscard)
  }

  @Test("should block swipe-to-dismiss and ask before discarding changes")
  func dirty() {
    var guardState = ShadowDismissGuard(hasUnsavedChanges: true)
    #expect(!guardState.allowsInteractiveDismiss)
    let dismissed = guardState.requestDismiss()
    #expect(!dismissed)
    #expect(guardState.isConfirmingDiscard)
  }

  @Test("should clear the changes when they are discarded")
  func discard() {
    var guardState = ShadowDismissGuard(hasUnsavedChanges: true)
    _ = guardState.requestDismiss()
    guardState.discard()
    #expect(!guardState.isConfirmingDiscard)
    #expect(guardState.allowsInteractiveDismiss)
    let dismissedAfterDiscard = guardState.requestDismiss()
    #expect(dismissedAfterDiscard)
  }

  @Test("should keep the changes when people keep editing")
  func keepEditing() {
    var guardState = ShadowDismissGuard(hasUnsavedChanges: true)
    _ = guardState.requestDismiss()
    guardState.keepEditing()
    #expect(!guardState.isConfirmingDiscard)
    #expect(guardState.hasUnsavedChanges)
    #expect(!guardState.allowsInteractiveDismiss)
  }

  @Test("should block every dismissal while busy and not ask to discard")
  func busy() {
    var guardState = ShadowDismissGuard(hasUnsavedChanges: true, isBusy: true)
    #expect(!guardState.allowsInteractiveDismiss)
    let dismissed = guardState.requestDismiss()
    #expect(!dismissed)
    #expect(!guardState.isConfirmingDiscard)
    guardState.isBusy = false
    guardState.hasUnsavedChanges = false
    #expect(guardState.allowsInteractiveDismiss)
  }

  @Test("should block dismissal while busy even with nothing unsaved")
  func busyClean() {
    var guardState = ShadowDismissGuard(isBusy: true)
    #expect(!guardState.allowsInteractiveDismiss)
    let dismissed = guardState.requestDismiss()
    #expect(!dismissed)
  }

  @Test("should allow dismissing once the changes are saved")
  func saved() {
    var guardState = ShadowDismissGuard(hasUnsavedChanges: true)
    guardState.hasUnsavedChanges = false
    #expect(guardState.allowsInteractiveDismiss)
    let dismissed = guardState.requestDismiss()
    #expect(dismissed)
  }
}

@Suite("Fitted detents")
struct ShadowFittedDetentsTests {
  @Test("should shrink an iPad form sheet to its content but never grow it past the form size")
  func formHeight() {
    #expect(ShadowFittedDetents.formHeight(content: 240.2, form: 600) == 241)
    #expect(ShadowFittedDetents.formHeight(content: 900, form: 600) == 600)
    #expect(ShadowFittedDetents.formHeight(content: nil, form: 600) == 600)
    #expect(ShadowFittedDetents.formHeight(content: 240, form: nil) == 240)
  }

  @Test("should start at medium until the content is measured")
  func unmeasured() {
    #expect(ShadowFittedDetents.detents(contentHeight: nil) == [.medium])
  }

  @Test("should fit the measured height, rounded up")
  func measured() {
    #expect(ShadowFittedDetents.detents(contentHeight: 211.2) == [.height(212)])
  }

  @Test("should add the navigation bar height above the content")
  func withBar() {
    #expect(ShadowFittedDetents.detents(contentHeight: 300, barHeight: 55.5) == [.height(356)])
  }
}

@Suite("Sheet content insets")
struct ShadowSheetContentInsetTests {
  @Test("should inset sheet content by at least the standard gutter")
  func standard() {
    #expect(ShadowSheetContentInsets.standard.inset >= Spacing.space4)
    #expect(ShadowSheetContentInsets.horizontalInset >= Spacing.space4)
  }

  @Test("should add no inset when the content brings its own")
  func none() {
    #expect(ShadowSheetContentInsets.none.inset == 0)
  }
}
