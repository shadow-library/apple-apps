import ReaderCore
import ShadowDesignSystem
import SwiftUI

enum ReaderRoute: Hashable {
  case read(ReaderRequest)
}

/// A reader window's value: only `ReaderOpening.window(for:)` builds one, so a window the system restores in a later launch can be told apart from one just
/// opened, and reopens its novel at the latest place instead of at the search hit or bookmark it was first opened for.
nonisolated struct ReaderWindowValue: Hashable, Codable, Sendable {
  let request: ReaderRequest
  let launch: UUID

  fileprivate init(request: ReaderRequest, launch: UUID) {
    self.request = request
    self.launch = launch
  }
}

enum ReaderOpening {
  static let windowID = "com.shadow.apps.reader.reader-window"
  static let restorationKey = "com.shadow.apps.reader.reader.open-novel"
  static let launch = UUID()

  static func window(for request: ReaderRequest) -> ReaderWindowValue {
    ReaderWindowValue(request: request, launch: launch)
  }

  static func request(in value: ReaderWindowValue, launch: UUID = launch) -> ReaderRequest {
    value.launch == launch ? value.request : ReaderRequest(novel: value.request.novel, id: value.request.id)
  }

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

struct ReaderWindowScene: Scene {
  let context: () -> ReaderContext?

  var body: some Scene {
    WindowGroup(id: ReaderOpening.windowID, for: ReaderWindowValue.self) { $value in
      ReaderWindowContent(request: value.map { ReaderOpening.request(in: $0) }, context: context())
    }
    #if os(macOS)
      .defaultSize(width: 860, height: 820)
    #endif
  }
}

private struct ReaderWindowContent: View {
  let request: ReaderRequest?
  let context: ReaderContext?

  var body: some View {
    if let request, let context {
      ReaderScreen(request: request, context: context)
    } else {
      ShadowContentUnavailable(
        Text("Nothing to read", tableName: "Reader"), systemImage: "book.closed", message: Text("Open a novel from your library.", tableName: "Reader"),
        identifier: ReaderAccessibilityID.windowEmpty)
    }
  }
}
