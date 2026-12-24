import Testing

@testable import Folio

@Suite("Values that change while they are edited", TestTimeLimit.quick)
struct EditDraftTests {
  @Test("should take over what changes elsewhere until something is changed here")
  func shouldFollowUntilChanged() {
    var draft = EditDraft("Call")
    draft.follow("Call Ann")
    #expect(draft.value == "Call Ann" && !draft.isChanged)
    draft.value = "Call Ann today"
    draft.follow("Write")
    #expect(draft.value == "Call Ann today" && draft.isChanged)
  }

  @Test("should have nothing to write once a change is taken back, whatever arrived meanwhile")
  func shouldForgetAChangeTakenBack() {
    var draft = EditDraft("Call")
    draft.value = "Call A"
    draft.follow("Write")
    draft.value = "Call"
    #expect(!draft.isChanged)
  }

  @Test("should follow again when its own change has been stored")
  func shouldFollowItsOwnChange() {
    var draft = EditDraft<Int?>(nil)
    draft.value = 2
    draft.follow(2)
    #expect(!draft.isChanged)
    draft.follow(3)
    #expect(draft.value == 3)
  }

  @Test("should count what was typed to start it as a change")
  func shouldStartWithWhatWasTyped() {
    let draft = EditDraft("Call", typed: "W")
    #expect(draft.value == "W" && draft.isChanged)
    #expect(!EditDraft("Call", typed: nil).isChanged)
  }
}
