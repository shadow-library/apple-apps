import NovelForgeCore
import ShadowDesignSystem
import SwiftUI

struct PendingCardSheet: View {
  @State private var model: ChatProposalCardModel
  @State private var presenter = ChatCardsPresenter()
  @Environment(\.dismiss) private var dismiss

  init(proposal: UUID, context: NovelContext) {
    _model = State(initialValue: ChatProposalCardModel(proposal: proposal, context: context, writer: CoreChatProposalWriter(context: context)))
  }

  var body: some View {
    ScrollView {
      ChatProposalCard(model: model, presenter: presenter).padding(Spacing.space4)
    }
    .shadowSheetHeader(
      Text("Suggested Changes", tableName: "Pending"), contentInsets: .none,
      cancel: ShadowSheetCancel(Text("Done", tableName: "Pending"), systemImage: "checkmark", identifier: PendingAccessibilityID.cardDone) { dismiss() }
    )
    .shadowSheetStyle(.form)
    .chatCardDialogs(presenter)
  }
}
