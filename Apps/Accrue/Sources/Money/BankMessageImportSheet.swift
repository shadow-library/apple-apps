#if os(iOS) && SHADOW_ACCRUE_BANK_MESSAGES
  import AccrueCore
  import ShadowDesignSystem
  import SwiftUI

  struct BankMessageImportSheet: View {
    let context: AccrueScreenContext
    @Environment(\.dismiss) private var dismiss
    @State private var debit: BankMessageExpense?
    @State private var refusal: Text?

    var body: some View {
      NavigationStack {
        if let debit {
          ExpenseFormScreen(editing: nil, bankMessage: debit, context: context)
        } else {
          Form {
            Text("Copy a completed debit alert from Messages, then paste it here to review the expense.", tableName: "Money")
            PasteButton(payloadType: String.self) { values in
              guard BankMessagePilot.isEnabled(in: context), let message = values.first else { return }
              switch BankMessageExpense.read(message) {
              case .debit(let draft):
                refusal = nil
                debit = draft
              case .notADebit:
                refusal = Text("This message doesn’t confirm a completed debit.", tableName: "Money")
              case .unsupported:
                refusal = Text("Shadow Accrue couldn’t read this bank alert. Try a supported HDFC Bank UPI or card alert.", tableName: "Money")
              }
            }
            .accessibilityIdentifier(MoneyAccessibilityID.bankMessagePaste)
            if let refusal {
              ShadowValidationMessage(refusal, identifier: MoneyAccessibilityID.bankMessageFeedback)
            }
          }
          .navigationTitle(Text("Import Bank Message", tableName: "Money"))
          .toolbar {
            ToolbarItem(placement: .cancellationAction) {
              Button {
                dismiss()
              } label: {
                Text("Cancel", tableName: "Money")
              }
              .accessibilityIdentifier(MoneyAccessibilityID.bankMessageCancel)
            }
          }
        }
      }
      .shadowSheetStyle(.form)
    }
  }
#endif
