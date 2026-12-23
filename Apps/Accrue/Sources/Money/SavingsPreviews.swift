#if DEBUG
  import Foundation
  import AccrueCore
  import ShadowCore
  import ShadowDesignSystem
  import ShadowStore
  import SwiftUI

  /// In-memory stores holding the demo's sample months: a monthly budget with five closed months, three of them depositing, and the "New bike" goal.
  private struct SavingsPreviewHost<Content: View>: View {
    @ViewBuilder let content: (AccrueScreenContext, SavingsSnapshot?) -> Content
    @State private var loaded: (context: AccrueScreenContext, snapshot: SavingsSnapshot?)?

    var body: some View {
      NavigationStack {
        if let loaded {
          content(loaded.context, loaded.snapshot).navigationDestination(for: AccrueRoute.self) { AccrueRouteView(route: $0, context: loaded.context) }
        } else {
          ProgressView()
        }
      }
      .task {
        guard loaded == nil, let context = try? AccrueScreenContext.inMemory(), let euro = CurrencyCode("EUR") else { return }
        try? await AccrueDemo.seed(context.store, now: context.clock.now(), zone: context.clock.deviceZone(), currency: euro)
        guard let today = try? await context.today().date else { return }
        let snapshot = try? await context.store.read { transaction in try SavingsSnapshot.load(in: transaction, today: today) }
        loaded = (context, snapshot)
      }
    }
  }

  #Preview("Overview with savings") {
    SavingsPreviewHost { context, _ in OverviewView(context: context) }.shadowTheme()
  }

  #Preview("Savings glance") {
    SavingsPreviewHost { _, snapshot in
      ScrollView {
        if let pot = snapshot?.pot(in: nil) {
          VStack(spacing: Spacing.space4) {
            SavingsGlanceCard(pots: [pot])
            SavingsSummary(pot: pot)
          }
          .padding(Spacing.space4)
        }
      }
    }
    .shadowTheme()
  }

  #Preview("Savings") {
    SavingsPreviewHost { context, _ in SavingsView(context: context) }.shadowTheme()
  }

  #Preview("Goal") {
    SavingsPreviewHost { context, snapshot in
      if let goal = snapshot?.pot(in: nil)?.allocation.active.first { GoalView(id: goal.id, context: context) }
    }
    .shadowTheme()
  }

  #Preview("New goal") {
    SavingsPreviewHost { context, _ in GoalFormScreen(editing: nil, context: context) }.shadowTheme()
  }

  #Preview("Buying a goal") {
    SavingsPreviewHost { context, snapshot in
      if let goal = snapshot?.pot(in: nil)?.allocation.active.first { ExpenseFormScreen(editing: nil, buying: goal.id, context: context) }
    }
    .shadowTheme()
  }
#endif
