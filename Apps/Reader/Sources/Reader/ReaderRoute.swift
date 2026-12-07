import ReaderCore
import SwiftUI

enum ReaderRoute: Hashable {
  case read(ReaderRequest)
}

enum ReaderOpening {
  static let restorationKey = "com.shadow.apps.reader.reader.open-novel"

  static func hook(_ request: Binding<ReaderRequest?>) -> (NovelID, ReadingAnchor?) -> Void {
    { novel, anchor in request.wrappedValue = ReaderRequest(novel: novel, anchor: anchor) }
  }
}

extension View {
  func readerDestinations(context: ReaderContext) -> some View {
    navigationDestination(for: ReaderRoute.self) { route in
      switch route {
      case .read(let request): ReaderScreen(request: request, context: context)
      }
    }
  }

  func readerPresentation(_ request: Binding<ReaderRequest?>, context: ReaderContext?) -> some View {
    modifier(ReaderPresentation(request: request, context: context))
  }
}

private struct ReaderPresentation: ViewModifier {
  @Binding var request: ReaderRequest?
  let context: ReaderContext?
  @SceneStorage(ReaderOpening.restorationKey) private var restored = ""

  func body(content: Content) -> some View {
    content
      #if os(iOS)
        .fullScreenCover(item: presented) { request in screen(request) }
      #else
        .sheet(item: presented) { request in
          screen(request).frame(minWidth: 720, idealWidth: 860, minHeight: 600, idealHeight: 800)
        }
      #endif
      .onAppear(perform: restore)
      .onChange(of: context != nil) { _, _ in restore() }
      .onChange(of: request?.novel) { _, novel in restored = novel?.text ?? "" }
  }

  private var presented: Binding<ReaderRequest?> {
    Binding(get: { context == nil ? nil : request }, set: { request = $0 })
  }

  @ViewBuilder
  private func screen(_ request: ReaderRequest) -> some View {
    if let context { ReaderScreen(request: request, context: context) { self.request = nil } }
  }

  private func restore() {
    guard request == nil, context != nil, let novel = NovelID(restored) else { return }
    request = ReaderRequest(novel: novel)
  }
}

extension FocusedValues {
  @Entry var readerModel: ReaderModel?
}
