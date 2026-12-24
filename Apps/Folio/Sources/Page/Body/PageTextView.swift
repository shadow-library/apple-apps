import FolioCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

/// A page with text: its header, its blocks and what belongs to it, in one lazy stack that scrolls as a whole.
struct PageTextView: View {
  let model: PageModel
  let editor: PageEditorModel
  let contents: PageContents

  private var layout: PageLayout { contents.header.page.layout }

  var body: some View {
    ScrollViewReader { proxy in
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 0) {
          PageHeaderView(model: model, contents: contents).padding(.bottom, Spacing.space4).pageFrame(layout).id(Self.top)
          text
        }
        .scrollTargetLayout()
      }
      .contentMargins(.bottom, Spacing.space10, for: .scrollContent)
      .scrollDisabled(model.coverPlace != nil)
      .scrollDismissesKeyboard(.interactively)
      .onScrollTargetVisibilityChange(idType: BlockID.self, threshold: 0.01) { model.shows($0) }
      .background { PageScroller(model: model, editor: editor, proxy: proxy) }
      .onScrollGeometryChange(for: CGFloat.self, of: { $0.contentInsets.bottom }) { old, new in
        // A keyboard that comes up would cover the line it was called for.
        guard new > old, let caret = model.caret, caret.isShort || caret.depth != nil else { return }
        proxy.scrollTo(caret.line, anchor: caret.depth.map { UnitPoint(x: 0.5, y: $0) })
      }
      .onScrollGeometryChange(for: CGFloat.self, of: { ($0.contentOffset.y + $0.contentInsets.top).rounded() }) { model.scrolled(to: $1) }
    }
  }

  @ViewBuilder
  private var text: some View {
    switch editor.phase {
    case .loading: PageLoading(extent: .section)
    case .gone: EmptyView()
    case .failed(let failure):
      ShadowCallout(
        Text(verbatim: failure.headline), message: failure.detail.map { Text(verbatim: $0) }, intent: .danger, identifier: PageAccessibilityID.textFailure
      ) {
        Button {
          editor.start()
        } label: {
          Text("Try Again", tableName: "Page")
        }
        .accessibilityIdentifier(PageAccessibilityID.textTryAgain)
      }
      .pageFrame(layout)
    case .ready:
      BlockList(model: editor, view: model.view, layout: layout)
      PageEnding(model: model, editor: editor, contents: contents).pageFrame(layout)
    }
  }

  static let top = "folio.page.top"
}

/// Scrolls the page to what the owner goes to, and keeps the menus up to date. It draws nothing, so that following the caret does not redraw the page.
private struct PageScroller: View {
  let model: PageModel
  let editor: PageEditorModel
  let proxy: ScrollViewProxy

  /// What was selected in this window last. The editor's own selection was another window's when that one was in front.
  @State private var followed = EditorSelection.none

  var body: some View {
    Color.clear
      .accessibilityHidden(true)
      .onChange(of: editor.phase, initial: true) { _, phase in if phase == .ready { arrive() } }
      .onChange(of: model.navigator.focus) { if let line = model.takeFocus() { scroll(to: line, Self.nearTop) } }
      .onChange(of: editor.selection) { _, new in
        model.commands.refresh(from: editor)
        guard editor.activeView == model.view else { return }
        let old = followed
        followed = new
        guard let block = CaretFollower.block(from: old, to: new), let line = editor.line(of: block) else { return }
        switch new {
        // Columns and tables are one line, perhaps a high one, and what is chosen in one of them is in sight already.
        case .blocks: if line == block || !model.isShown(line) { scroll(to: line, nil) }
        case .text: comeToCaret()
        case .none: break
        }
      }
      .onChange(of: editor.revision) {
        model.commands.refresh(from: editor)
        model.find.pageChanged()
      }
      .onChange(of: editor.structure) {
        // The caret's line may have moved. One the owner scrolled away from stays where it is.
        if let caret = model.caret, caret.isShort, model.isShown(caret.line) { scroll(to: caret.line, nil) }
      }
      .onChange(of: model.find.reveals) {
        guard let match = model.find.current, let line = editor.reveal(match.block) else { return }
        let depth = CaretFollower.depth(of: match.place, at: match.range.lowerBound, on: line, in: editor.editor.tree)
        scroll(to: line, UnitPoint(x: 0.5, y: depth ?? 0.5))
      }
      .onChange(of: model.chosenHeading) { _, heading in if let heading, let line = editor.reveal(heading.block) { scroll(to: line, .top) } }
      .onChange(of: editor.topExit) { _, exit in
        guard exit?.view == model.view else { return }
        proxy.scrollTo(PageTextView.top, anchor: .top)
        model.titleRequest = .end
      }
  }

  private func arrive() {
    model.commands.refresh(from: editor)
    if let line = model.arrive() {
      scroll(to: line, editor.selection == .none ? .top : Self.nearTop)
    } else if model.isBlank, model.title.text.isEmpty, model.contents.state.value??.header.standing == .live, editor.isEditable {
      model.titleRequest = .all
    }
  }

  /// A text on screen shows its caret itself; one that is not there yet has to come first.
  private func comeToCaret() {
    guard let caret = model.caret, !model.isShown(caret.line) else { return }
    scroll(to: caret.line, caret.depth.map { UnitPoint(x: 0.5, y: $0) })
  }

  /// The lines are laid out after this change, and only then can one be scrolled to.
  private func scroll(to line: BlockID, _ anchor: UnitPoint?) {
    Task {
      await Task.yield()
      proxy.scrollTo(line, anchor: anchor)
    }
  }

  private static let nearTop = UnitPoint(x: 0.5, y: 0.2)
}
