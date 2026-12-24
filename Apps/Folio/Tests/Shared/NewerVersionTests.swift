import FolioCore
import Testing

@testable import Folio

@Suite("Choices beside a newer version’s", TestTimeLimit.quick)
struct NewerVersionTests {
  @Test func shouldTellAChoiceFromWhatIsShownInItsPlace() {
    let shown = StoredPick(FolioColor.gray, isNewer: true)
    #expect(shown == .newer && shown.choice == nil, "its own line writes nothing")
    #expect(shown != .known(.gray) && StoredPick.known(FolioColor.gray).choice == .gray, "what this version falls back to can be chosen too")
    #expect(StoredPick(FolioColor.red, isNewer: false) == .known(.red))
    #expect(StoredPick<FolioColor?>.known(nil).choice != nil, "to choose nothing is a choice")
  }

  @Test func shouldHoldADraftAsNewerUntilSomethingIsChosen() {
    var draft = StoredDraft<PageIcon>(nil, isNewer: true)
    #expect(draft.isNewer && draft.value == nil)
    let opened = draft
    draft.value = nil
    #expect(!draft.isNewer && draft != opened, "taking it away is a choice")
    draft.value = .emoji("🌱")
    #expect(draft.value == .emoji("🌱"))
  }
}
