import FolioCore
import Foundation
import PhotosUI
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI
import UniformTypeIdentifiers

#if os(macOS)
  import AppKit
#endif

/// An emoji, a symbol in a color, or a picture. Every choice goes to the binding at once.
struct IconPicker: View {
  @Binding var selection: PageIcon?
  @Environment(FolioServices.self) private var services

  var body: some View { IconPickerPanel(selection: $selection, services: services) }
}

private struct IconPickerPanel: View {
  enum Kind: String, CaseIterable {
    case emoji, symbol, picture

    init(of icon: PageIcon?) {
      self =
        switch icon {
        case .emoji, .unsupported, nil: .emoji
        case .symbol: .symbol
        case .image: .picture
        }
    }
  }

  @Binding var selection: PageIcon?
  let services: FolioServices
  @State private var kind: Kind
  @State private var query = ""
  @State private var color: FolioColor?
  @State private var recents: RecentIcons
  @State private var picked: PhotosPickerItem?
  @State private var isChoosingFile = false
  @State private var work = SheetWork()
  @FocusState private var isSearching: Bool

  init(selection: Binding<PageIcon?>, services: FolioServices) {
    _selection = selection
    self.services = services
    _kind = State(initialValue: Kind(of: selection.wrappedValue))
    _recents = State(initialValue: RecentIcons(in: services.defaults))
    if case .symbol(_, let color)? = selection.wrappedValue { _color = State(initialValue: color) }
  }

  var body: some View {
    VStack(spacing: Spacing.space3) {
      HStack(spacing: Spacing.space2) {
        Picker(selection: $kind) {
          Text("Emoji", tableName: "Workspace").tag(Kind.emoji)
          Text("Symbol", tableName: "Workspace").tag(Kind.symbol)
          Text("Picture", tableName: "Workspace").tag(Kind.picture)
        } label: {
          Text("Icon", tableName: "Workspace")
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .accessibilityIdentifier(LibraryAccessibilityID.iconKind)
        if selection != nil {
          Button {
            selection = nil
          } label: {
            Text("Remove", tableName: "Workspace")
          }
          .buttonStyle(.shadowPlain)
          .accessibilityIdentifier(LibraryAccessibilityID.iconRemove)
        }
      }
      if kind == .picture {
        picture
      } else {
        search
        if kind == .symbol { ColorPickerRow(selection: Binding(get: { color }, set: paint)) }
        ScrollView { if kind == .emoji { emoji } else { symbols } }.scrollBounceBehavior(.basedOnSize)
      }
    }
    .padding(Spacing.space4)
    .frame(minWidth: Self.minimumWidth, idealWidth: Self.idealWidth, minHeight: Self.minimumHeight, idealHeight: Self.idealHeight, alignment: .top)
    .onChange(of: kind) { query = "" }
    .onChange(of: query) { _, text in
      guard kind == .emoji, let typed = EmojiCatalog.emoji(in: text) else { return }
      choose(.emoji(typed))
      query = ""
    }
    .failureAlert(work)
  }

  private var search: some View {
    HStack(spacing: Spacing.space2) {
      TextField(text: $query) { kind == .emoji ? Text("Search or type an emoji", tableName: "Workspace") : Text("Search symbols", tableName: "Workspace") }
        .focused($isSearching)
        .autocorrectionDisabled()
        #if os(iOS)
          .textInputAutocapitalization(.never)
        #endif
        .submitLabel(.done)
        .onSubmit(takeFirst)
        // Under a finger the keyboard would cover what there is to choose from.
        .onAppear { if ShadowDensity.current != .touch { isSearching = true } }
        .shadowField(isFocused: isSearching, identifier: LibraryAccessibilityID.iconSearch)
      #if os(macOS)
        if kind == .emoji {
          IconButton(title: Text("Show All Emoji", tableName: "Workspace"), systemImage: "face.smiling", identifier: LibraryAccessibilityID.iconPalette) {
            // The system's palette types into the field that has the focus.
            isSearching = true
            NSApp.orderFrontCharacterPalette(nil)
          }
        }
      #endif
    }
  }

  @ViewBuilder
  private var emoji: some View {
    if query.isEmpty {
      VStack(alignment: .leading, spacing: Spacing.space4) {
        recentSection { if case .emoji = $0 { true } else { false } }
        ForEach(EmojiCatalog.groups) { group in section(Text(group.title), group.emoji.map { .emoji($0.text) }) }
      }
    } else {
      results(EmojiCatalog.matching(query).map { .emoji($0.text) })
    }
  }

  @ViewBuilder
  private var symbols: some View {
    if query.isEmpty {
      VStack(alignment: .leading, spacing: Spacing.space4) {
        recentSection { if case .symbol = $0 { true } else { false } }
        ForEach(SymbolCatalog.groups) { group in section(Text(group.title), group.symbols.map { .symbol($0.name, color) }) }
      }
    } else {
      results(SymbolCatalog.matching(query).map { .symbol($0.name, color) })
    }
  }

  @ViewBuilder
  private func recentSection(_ isShown: (PageIcon) -> Bool) -> some View {
    let icons = recents.icons.filter(isShown)
    if !icons.isEmpty { section(Text("Recently used", tableName: "Workspace"), icons) }
  }

  private func section(_ title: Text, _ icons: [PageIcon]) -> some View {
    VStack(alignment: .leading, spacing: Spacing.space1) {
      ShadowSectionHeader(title)
      grid(icons)
    }
  }

  @ViewBuilder
  private func results(_ icons: [PageIcon]) -> some View {
    if icons.isEmpty {
      ShadowContentUnavailable(Text("Nothing found", tableName: "Workspace"), kind: .noResults, message: Text("Try another English word.", tableName: "Workspace"))
    } else {
      grid(icons)
    }
  }

  private func grid(_ icons: [PageIcon]) -> some View {
    LazyVGrid(columns: [GridItem(.adaptive(minimum: Self.cell), spacing: 0)], spacing: 0) {
      ForEach(icons, id: \.self) { icon in
        Button {
          choose(icon)
        } label: {
          PageIconView(icon: icon, variant: .page, side: Spacing.space6)
            .frame(minWidth: Self.cell, minHeight: Self.cell)
            .background(icon == selection ? ShadowColor.accentSoft : Color.clear, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: Self.label(icon)))
        .accessibilityAddTraits(icon == selection ? .isSelected : [])
        .accessibilityIdentifier(LibraryAccessibilityID.icon(icon))
      }
    }
  }

  private var picture: some View {
    VStack(spacing: Spacing.space4) {
      if case .image? = selection {
        PageIconView(icon: selection, variant: .page, side: Self.preview)
      } else {
        Image(systemName: "photo").font(.system(size: Self.preview / 2)).foregroundStyle(ShadowColor.textTertiary).frame(width: Self.preview, height: Self.preview)
          .accessibilityHidden(true)
      }
      VStack(spacing: Spacing.space2) {
        PhotosPicker(selection: $picked, matching: .images) { Text("Choose from Photos…", tableName: "Workspace").frame(maxWidth: .infinity) }
          .buttonStyle(.shadowBordered)
          .accessibilityIdentifier(LibraryAccessibilityID.iconPhotos)
        Button {
          isChoosingFile = true
        } label: {
          Text("Choose from Files…", tableName: "Workspace").frame(maxWidth: .infinity)
        }
        .buttonStyle(.shadowBordered)
        .accessibilityIdentifier(LibraryAccessibilityID.iconFiles)
      }
      .disabled(work.isBusy)
      if work.isBusy {
        ProgressView()
      } else {
        Text("The picture is kept small, at up to 512 pixels.", tableName: "Workspace").shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary).multilineTextAlignment(
          .center)
      }
    }
    .frame(maxWidth: Self.idealWidth)
    .padding(.top, Spacing.space4)
    .onChange(of: picked) { _, item in
      guard let item else { return }
      picked = nil
      take {
        guard let data = try await item.loadTransferable(type: Data.self) else { return nil }
        return await IconPicture.shrunk(data)
      }
    }
    .fileImporter(isPresented: $isChoosingFile, allowedContentTypes: [.image]) { result in
      guard case .success(let url) = result else { return }
      take { await IconPicture.shrunk(contentsOf: url) }
    }
  }

  private func choose(_ icon: PageIcon) {
    selection = icon
    recents.note(icon, in: services.defaults)
  }

  private func takeFirst() {
    guard !query.isEmpty else { return }
    let first: PageIcon? = kind == .emoji ? EmojiCatalog.matching(query).first.map { .emoji($0.text) } : SymbolCatalog.matching(query).first.map { .symbol($0.name, color) }
    if let first { choose(first) }
  }

  private func paint(_ chosen: FolioColor?) {
    color = chosen
    if case .symbol(let name, _)? = selection { choose(.symbol(name, chosen)) }
  }

  private func take(_ load: @escaping @MainActor () async throws -> IconPicture?) {
    work.run {
      guard let picture = try await load() else {
        work.failure = PresentedError(headline: String(localized: "This picture can’t be read.", table: "Workspace"), detail: nil)
        return
      }
      let file = try await services.workspace.addFile(
        picture.data, name: "icon.\(picture.type.preferredFilenameExtension ?? "png")", type: picture.type.identifier, size: (picture.width, picture.height))
      selection = .image(file.blob)
    }
  }

  private static func label(_ icon: PageIcon) -> String {
    switch icon {
    case .emoji(let text): text
    case .symbol(let name, _): SymbolCatalog.label(of: name)
    case .image, .unsupported: ""
    }
  }

  private static var cell: CGFloat { ShadowDensity.current == .touch ? ShadowMetrics.tapTarget : ShadowMetrics.controlMacLg + Spacing.space1 }
  private static let preview: CGFloat = 96
  private static let minimumWidth: CGFloat = 280
  private static let idealWidth: CGFloat = 360
  private static let minimumHeight: CGFloat = 300
  private static let idealHeight: CGFloat = 420
}
