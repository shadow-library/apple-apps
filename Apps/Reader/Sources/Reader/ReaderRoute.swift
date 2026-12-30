import ReaderCore
import SwiftUI

extension View {
  func readerPresentation(_ request: Binding<ReaderRequest?>, context: ReaderContext?) -> some View {
    modifier(ReaderPresentation(request: request, context: context))
  }
}

private struct ReaderPresentation: ViewModifier {
  private static let restorationKey = "com.shadow.apps.reader.reader.open-novel"

  @Binding var request: ReaderRequest?
  let context: ReaderContext?
  @SceneStorage(Self.restorationKey) private var restored = ""
  @Environment(\.colorScheme) private var colorScheme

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
    if let context { ReaderScreen(request: request, context: context, appScheme: colorScheme) { self.request = nil } }
  }

  private func restore() {
    guard request == nil, context != nil, let novel = NovelID(restored) else { return }
    request = ReaderRequest(novel: novel)
  }
}

extension FocusedValues {
  @Entry var readerModel: ReaderModel?
}
