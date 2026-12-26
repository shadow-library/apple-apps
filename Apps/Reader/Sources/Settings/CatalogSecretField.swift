import ShadowDesignSystem
import SwiftUI

#if os(iOS)
  import UIKit

  /// iOS offers to save the text of a lone secure field beside a plain one once it leaves the screen, whatever its content type, and what is saved syncs
  /// through iCloud Keychain. This one leaves empty, so there is nothing to offer.
  struct CatalogSecretField: UIViewRepresentable {
    @Binding var text: String
    let prompt: String?
    let returnKey: UIReturnKeyType
    let onSubmit: () -> Void

    func makeUIView(context: Context) -> LeavingEmptyTextField {
      let field = LeavingEmptyTextField()
      field.isSecureTextEntry = true
      field.textContentType = .oneTimeCode
      field.autocorrectionType = .no
      field.spellCheckingType = .no
      field.inlinePredictionType = .no
      field.autocapitalizationType = .none
      field.smartQuotesType = .no
      field.smartDashesType = .no
      field.smartInsertDeleteType = .no
      field.font = .preferredFont(forTextStyle: .body)
      field.adjustsFontForContentSizeCategory = true
      field.delegate = context.coordinator
      field.addTarget(context.coordinator, action: #selector(Coordinator.changed), for: .editingChanged)
      field.current = { [coordinator = context.coordinator] in coordinator.field.text }
      return field
    }

    func updateUIView(_ field: LeavingEmptyTextField, context: Context) {
      context.coordinator.field = self
      field.attributedPlaceholder = prompt.map { NSAttributedString(string: $0, attributes: [.foregroundColor: UIColor(ShadowColor.textPlaceholder)]) }
      field.returnKeyType = returnKey
      field.isEnabled = context.environment.isEnabled
      if field.window != nil, field.text != text { field.text = text }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView field: LeavingEmptyTextField, context: Context) -> CGSize? {
      CGSize(width: proposal.width ?? field.intrinsicContentSize.width, height: field.intrinsicContentSize.height)
    }

    func makeCoordinator() -> Coordinator { Coordinator(field: self) }

    final class Coordinator: NSObject, UITextFieldDelegate {
      var field: CatalogSecretField

      init(field: CatalogSecretField) {
        self.field = field
      }

      @objc func changed(_ sender: UITextField) {
        field.text = sender.text ?? ""
      }

      func textFieldShouldReturn(_ sender: UITextField) -> Bool {
        field.onSubmit()
        return false
      }
    }
  }

  final class LeavingEmptyTextField: UITextField {
    var current: () -> String = { "" }

    override func willMove(toWindow window: UIWindow?) {
      super.willMove(toWindow: window)
      if window == nil { text = nil }
    }

    override func didMoveToWindow() {
      super.didMoveToWindow()
      if window != nil { text = current() }
    }
  }
#endif
