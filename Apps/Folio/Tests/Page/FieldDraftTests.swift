import Testing

@testable import Folio

@Suite("Field draft", TestTimeLimit.quick)
nonisolated struct FieldDraftTests {
  @Test func shouldFollowTheStoreUntilTheOwnerTypes() {
    var draft = FieldDraft("Plan")
    #expect(draft.hear("Plans") && draft.text == "Plans" && !draft.isUnsaved)
    draft.type("Plans for May")
    #expect(!draft.hear("Other") && draft.text == "Plans for May" && draft.isUnsaved)
    #expect(draft.beginSave() == "Plans for May" && draft.beginSave() == nil)
    #expect(!draft.endSave(succeeded: true) && !draft.isUnsaved)
  }

  @Test func shouldKeepWhatIsTypedWhileItSaves() {
    var draft = FieldDraft("A")
    draft.type("AB")
    #expect(draft.beginSave() == "AB")
    draft.type("ABC")
    #expect(!draft.hear("AB") && !draft.endSave(succeeded: true))
    #expect(draft.text == "ABC" && draft.isUnsaved && draft.beginSave() == "ABC")
  }

  @Test func shouldIgnoreTheOldWordsAnnouncedLate() {
    var draft = FieldDraft("A")
    draft.type("B")
    _ = draft.beginSave()
    draft.endSave(succeeded: true)
    #expect(!draft.hear("A") && draft.text == "B")
    #expect(!draft.hear("B") && draft.hear("A") && draft.text == "A", "after the store said the new words, the old ones are another device's")
  }

  @Test func shouldTakeWhatAnotherDeviceWroteDuringASave() {
    var draft = FieldDraft("A")
    draft.type("B")
    _ = draft.beginSave()
    #expect(!draft.hear("C") && draft.text == "B")
    #expect(draft.endSave(succeeded: true) && draft.text == "C" && !draft.isUnsaved)
  }

  @Test func shouldStayUnsavedAfterAFailure() {
    var draft = FieldDraft("A")
    draft.type("B")
    _ = draft.beginSave()
    draft.endSave(succeeded: false)
    #expect(draft.isUnsaved && draft.text == "B" && draft.beginSave() == "B")
    draft.endSave(succeeded: true)
    draft.type("A")
    #expect(draft.beginSave() == "A", "going back to the old words is a change too")
  }
}
