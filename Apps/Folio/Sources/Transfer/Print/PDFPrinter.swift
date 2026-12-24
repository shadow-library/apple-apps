import Foundation
import PDFKit
import SwiftUI

#if canImport(UIKit)
  import UIKit
#else
  import AppKit
#endif

/// The view the print panel belongs to.
@MainActor
final class PrintAnchor {
  #if canImport(UIKit)
    fileprivate weak var view: UIView?
  #else
    fileprivate weak var view: NSView?
  #endif
}

/// Shows the system’s print panel for a PDF.
@MainActor
enum PDFPrinter {
  static var isAvailable: Bool {
    #if canImport(UIKit)
      UIPrintInteractionController.isPrintingAvailable
    #else
      true
    #endif
  }

  /// Under a UI test all is made ready but the panel, which a flow cannot leave again, stays closed, and the screen says how often it was asked for.
  static var keepsPanelClosed: Bool {
    #if DEBUG
      FolioUITestMode.current != nil
    #else
      false
    #endif
  }

  /// False when the panel could not be shown. `failed` is called when the printer refuses later on.
  static func show(_ url: URL, title: String, isLandscape: Bool, from anchor: PrintAnchor, failed: @escaping @MainActor () -> Void) -> Bool {
    #if canImport(UIKit)
      guard UIPrintInteractionController.canPrint(url) else { return false }
      let info = UIPrintInfo.printInfo()
      info.jobName = title
      info.outputType = .general
      info.orientation = isLandscape ? .landscape : .portrait
      let controller = UIPrintInteractionController.shared
      controller.printInfo = info
      controller.printingItem = url
      if keepsPanelClosed { return true }
      let ended: UIPrintInteractionController.CompletionHandler = { _, _, error in if error != nil { failed() } }
      if let view = anchor.view, view.traitCollection.userInterfaceIdiom == .pad {
        return controller.present(from: view.bounds, in: view, animated: true, completionHandler: ended)
      }
      return controller.present(animated: true, completionHandler: ended)
    #else
      guard let document = PDFDocument(url: url) else { return false }
      let info = NSPrintInfo.shared.copy() as? NSPrintInfo ?? NSPrintInfo()
      info.orientation = isLandscape ? .landscape : .portrait
      if let sheet = document.page(at: 0)?.bounds(for: .mediaBox).size { info.paperSize = sheet }
      // The sheets have margins of their own, and further ones would make everything smaller.
      info.topMargin = 0
      info.bottomMargin = 0
      info.leftMargin = 0
      info.rightMargin = 0
      guard let operation = document.printOperation(for: info, scalingMode: .pageScaleDownToFit, autoRotate: true) else { return false }
      operation.jobTitle = title
      operation.showsPrintPanel = true
      operation.showsProgressPanel = true
      if keepsPanelClosed { return true }
      if let window = anchor.view?.window {
        operation.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
      } else {
        operation.run()
      }
      return true
    #endif
  }
}

/// Lies behind the button that prints, where the panel of an iPad points to.
struct PrintAnchorView {
  let anchor: PrintAnchor
}

#if canImport(UIKit)
  extension PrintAnchorView: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
      let view = UIView()
      view.isUserInteractionEnabled = false
      anchor.view = view
      return view
    }

    func updateUIView(_ view: UIView, context: Context) { anchor.view = view }
  }
#else
  extension PrintAnchorView: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
      let view = NSView()
      anchor.view = view
      return view
    }

    func updateNSView(_ view: NSView, context: Context) { anchor.view = view }
  }
#endif
