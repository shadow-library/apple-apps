#if os(macOS)
  import AppKit
  import SwiftUI
  import Testing
  import UniformTypeIdentifiers

  @testable import ShadowDesignSystem

  private struct Item: Identifiable {
    let id: Int
    let date: Date
  }

  @MainActor
  @Suite("Component render", TestTimeLimit.quick)
  struct ComponentRenderTests {
    private static let date = Date(timeIntervalSince1970: 1_800_000_000)
    private static let words = Text(verbatim: "Chapter one")
    private static let labels = ShadowNotificationLabels(
      today: "Today", yesterday: "Yesterday", earlier: "Earlier", markRead: "Read", markUnread: "Unread", delete: "Delete", unread: "New")
    private static let notifications = [ShadowNotification(id: 1, title: "A title", message: "A message", date: date)]
    private static let commands = [ShadowCommandSection(id: "s", title: "Section", commands: [ShadowCommand(id: "c", title: "Open", systemImage: "doc") {}])]

    private static let components: [(name: String, view: () -> AnyView)] = [
      ("iconButton", { AnyView(ShadowIconButton("Add", systemImage: "plus") {}) }),
      ("iconButtonGroup", { AnyView(ShadowIconButtonGroup { ShadowIconButton("Add", systemImage: "plus") {} }) }),
      (
        "card",
        {
          AnyView(
            ShadowCard {
              words
            } header: {
              ShadowCardHeader("Title") { words }
            } footer: {
              words
            })
        }
      ),
      (
        "cardStyle",
        {
          AnyView(
            Button {
            } label: {
              words
            }.buttonStyle(ShadowCardButtonStyle()))
        }
      ),
      (
        "buttonStyle",
        {
          AnyView(
            Button {
            } label: {
              words
            }.buttonStyle(ShadowButtonStyle(.filled)))
        }
      ),
      (
        "rowStyle",
        {
          AnyView(
            Button {
            } label: {
              words
            }.buttonStyle(ShadowRowButtonStyle()))
        }
      ),
      ("chartLegend", { AnyView(ShadowChartLegend([1, 2]) { Text(verbatim: "\($0)") }) }),
      ("chartCallout", { AnyView(ShadowChartCallout(title: words, value: words)) }),
      ("pageControl", { AnyView(ShadowPageControl(count: 3, selection: .constant(1), label: words) { _ in words }) }),
      ("steps", { AnyView(ShadowSteps(current: 1, titles: [words, words, words]) { _ in words }) }),
      ("tableSkeleton", { AnyView(ShadowTableSkeleton(columns: [0.5, 0.3])) }),
      ("tableIdentifier", { AnyView(ShadowTableIdentifier("abc-123")) }),
      ("tableNumber", { AnyView(ShadowTableNumber(words)) }),
      ("timelineItem", { AnyView(ShadowTimelineItem(status: .current, title: words, detail: words, time: words) { words }) }),
      ("timeline", { AnyView(ShadowTimeline([Item(id: 1, date: date)]) { _ in words }) }),
      ("fileRow", { AnyView(ShadowFileRow(title: words, detail: words, systemImage: "doc", state: .uploading(progress: 0.5)) { words }) }),
      ("fileDropZone", { AnyView(ShadowFileDropZone(onDrop: { _ in true }) { _ in words }) }),
      ("fileContentDropZone", { AnyView(ShadowFileDropZone(of: [.image], onDrop: { _ in true }) { _ in words }) }),
      ("oneTimeCode", { AnyView(ShadowOneTimeCodeField("Code", code: .constant("12"), value: { _ in words }, onComplete: { _ in })) }),
      ("passwordField", { AnyView(ShadowPasswordField("Key", text: .constant("secret"), showLabel: "Show", hideLabel: "Hide")) }),
      ("ratingInput", { AnyView(ShadowRating("Rating", value: .constant(3)) { _ in words }) }),
      ("ratingDisplay", { AnyView(ShadowRating("Rating", rating: 3.5, showsValue: true) { _ in words }) }),
      ("rowLabel", { AnyView(ShadowRowLabel("Title", subtitle: "Subtitle")) }),
      ("searchField", { AnyView(ShadowSearchField("Search", text: .constant("a"), clearLabel: "Clear")) }),
      ("stepper", { AnyView(ShadowStepper("Count", value: .constant(2), in: 0...5)) }),
      ("swatchPicker", { AnyView(ShadowSwatchPicker(selection: .constant(1), swatches: [ShadowSwatch(id: 1, color: ShadowColor.accent, label: "One")])) }),
      ("textEditor", { AnyView(ShadowTextEditor(text: .constant("Text"), placeholder: words, limit: 10) { _ in words }) }),
      ("tokenField", { AnyView(ShadowTokenField("Tags", tokens: .constant(["a"]), rules: ShadowTokenRules<String>()) { _ in words }) }),
      ("adaptiveColumns", { AnyView(ShadowAdaptiveColumns { words }) }),
      ("disclosure", { AnyView(DisclosureGroup("More") { words }.disclosureGroupStyle(ShadowDisclosureGroupStyle())) }),
      (
        "groupedSection",
        {
          AnyView(
            ShadowGroupedSection {
              words
            } header: {
              words
            } footer: {
              words
            })
        }
      ),
      ("labeledContent", { AnyView(ShadowLabeledContent(title: words) { words }) }),
      ("identifierText", { AnyView(ShadowIdentifierText("abc-123")) }),
      (
        "detailsForm",
        {
          AnyView(
            ShadowDetailsForm {
              words
            } header: {
              words
            })
        }
      ),
      ("symbolTile", { AnyView(ShadowSymbolTile(systemImage: "star")) }),
      ("listRow", { AnyView(ShadowListRow(title: words, subtitle: words, value: words, accessory: .chevron)) }),
      ("sectionHeader", { AnyView(ShadowSectionHeader(words)) }),
      ("notificationRow", { AnyView(ShadowNotificationRow(notifications[0], now: date, unreadLabel: "New")) }),
      (
        "notificationSections",
        {
          AnyView(
            VStack { ShadowNotificationSections(notifications, now: date, labels: labels, onOpen: { _ in }, onToggleRead: { _ in }, onDelete: { _ in }) })
        }
      ),
      ("markAllRead", { AnyView(ShadowMarkAllReadButton("Mark all", unreadCount: 2) {}) }),
      ("sidebarLabel", { AnyView(ShadowSidebarLabel(words, systemImage: "book")) }),
      ("sidebarHeader", { AnyView(ShadowSidebarHeader(words)) }),
      ("accountMenu", { AnyView(ShadowAccountMenu("Account", name: "Ada", email: "a@example.com", signOutTitle: "Sign out", onAccount: {}, onSignOut: {}) { words }) }),
      ("commandPalette", { AnyView(ShadowCommandPalette(sections: commands, query: .constant(""), prompt: "Search", emptyTitle: "None") {}.frame(height: 300)) }),
      ("commandResults", { AnyView(VStack { ShadowCommandSearchResults(sections: commands, query: "op") }) }),
      (
        "organizationSwitcher",
        { AnyView(ShadowOrganizationSwitcher("Organisation", organizations: [ShadowOrganization(id: "a", name: "A", detail: "d")], selection: .constant("a"))) }
      ),
      ("toast", { AnyView(ShadowToastView(ShadowToast("Saved"))) }),
      ("avatar", { AnyView(ShadowAvatar(name: "Ada Lovelace")) }),
      ("avatarGroup", { AnyView(ShadowAvatarGroup([ShadowAvatarMember(id: "a", name: "Ada")], totalCount: 4)) }),
      ("badge", { AnyView(ShadowBadge(words, intent: .success)) }),
      ("countBadge", { AnyView(ShadowBadge(count: 120)) }),
      ("callout", { AnyView(ShadowCallout(words, message: words) { EmptyView() }) }),
      ("capacityGauge", { AnyView(ShadowCapacityGauge("Used", value: 0.4)) }),
      ("contentUnavailable", { AnyView(ShadowContentUnavailable(words, systemImage: "tray", message: words) { EmptyView() }) }),
      (
        "welcome",
        {
          AnyView(
            ShadowWelcome(mark: Image(systemName: "book"), title: words, features: [ShadowWelcomeFeature(id: "a", systemImage: "book", title: words, message: words)], note: words)
            {
              Button {
              } label: {
                words
              }
            })
        }
      ),
      ("loading", { AnyView(ShadowLoading(words)) }),
      ("skeletonLine", { AnyView(ShadowSkeletonLine()) }),
      ("skeletonCircle", { AnyView(ShadowSkeletonCircle()) }),
      ("skeletonRectangle", { AnyView(ShadowSkeletonRectangle(width: 80, height: 20)) }),
      ("sparkline", { AnyView(ShadowSparkline([1, 3, 2, 5]).frame(width: 100, height: 30)) }),
      ("deltaBadge", { AnyView(ShadowDeltaBadge(ShadowDelta(change: 3))) }),
      ("statistic", { AnyView(ShadowStatistic(words, value: words, caption: words) { EmptyView() }) }),
      ("capacityStatistic", { AnyView(ShadowCapacityStatistic("Used", value: 0.4, valueText: words)) }),
      ("statisticGrid", { AnyView(ShadowStatisticGrid { words }) }),
      ("tag", { AnyView(ShadowTag(words, systemImage: "tag")) }),
      ("glassGroup", { AnyView(ShadowGlassGroup { words }) }),
      ("validation", { AnyView(ShadowValidationMessage(words)) }),
      ("linearProgress", { AnyView(ProgressView(value: 0.5).progressViewStyle(ShadowLinearProgressStyle())) }),
      ("ringProgress", { AnyView(ProgressView(value: 0.5).progressViewStyle(ShadowRingProgressStyle())) }),
    ]

    private static func host(_ view: AnyView, size: DynamicTypeSize) -> (size: CGSize, distinctPixels: Int) {
      let hosting = NSHostingView(rootView: view.dynamicTypeSize(size).frame(width: 320).fixedSize(horizontal: false, vertical: true).background(ShadowColor.surfaceApp))
      hosting.frame = CGRect(origin: .zero, size: hosting.fittingSize)
      hosting.layoutSubtreeIfNeeded()
      guard let bitmap = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds), let data = bitmap.bitmapData else { return (hosting.fittingSize, 0) }
      hosting.cacheDisplay(in: hosting.bounds, to: bitmap)
      var pixels: Set<UInt32> = []
      let stride = bitmap.bitsPerPixel / 8
      for y in 0..<bitmap.pixelsHigh {
        for x in 0..<bitmap.pixelsWide {
          let offset = y * bitmap.bytesPerRow + x * stride
          pixels.insert(UInt32(data[offset]) << 16 | UInt32(data[offset + 1]) << 8 | UInt32(data[offset + 2]))
          if pixels.count > 1 { return (hosting.fittingSize, pixels.count) }
        }
      }
      return (hosting.fittingSize, pixels.count)
    }

    @Test("should lay out and draw every public component at the default and an accessibility text size")
    func shouldDrawEveryComponent() {
      for component in Self.components {
        for size in [DynamicTypeSize.large, .accessibility3] {
          let drawn = Self.host(component.view(), size: size)
          #expect(drawn.size.width >= 320 && drawn.size.height > 0, "\(component.name) at \(size): \(drawn.size)")
          #expect(drawn.distinctPixels > 1, "\(component.name) at \(size) drew one flat colour")
        }
      }
    }

    @Test("should tell an empty view from a drawn one")
    func shouldTellAnEmptyViewFromADrawnOne() {
      #expect(Self.host(AnyView(Color.clear.frame(height: 20)), size: .large).distinctPixels <= 1)
    }
  }
#endif
