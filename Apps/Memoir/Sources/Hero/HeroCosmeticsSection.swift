import MemoirCore
import ShadowDesignSystem
import SwiftUI

private struct UnlockOffer: Identifiable {
  let cosmetic: CosmeticID
  var id: String { cosmetic.rawValue }
}

/// Cosmetics change nothing about how the game plays; a purchase asks first, an equip does not (`cosmetics-panel.tsx`).
struct HeroCosmeticsSection: View {
  let deck: HeroDeck
  let model: HeroModel
  @State private var confirming: UnlockOffer?

  var body: some View {
    let offers = deck.cosmetics.map { (standing: $0, offer: CosmeticOffer($0, in: deck)) }
    VStack(alignment: .leading, spacing: Spacing.space4) {
      VStack(alignment: .leading, spacing: Spacing.space1) {
        Text(verbatim: HeroCopy.coins(deck.coins)).shadowFont(.title3).monospacedDigit().foregroundStyle(ShadowColor.textPrimary)
          .accessibilityIdentifier(HeroAccessibilityID.cosmeticsCoins)
        Text("Coins come from kept quests and crowns. They cannot be bought, and nothing here changes how the game plays.", tableName: "Hero")
          .shadowFont(.footnote)
          .foregroundStyle(ShadowColor.textSecondary)
        if offers.contains(where: { if case .short = $0.offer { true } else { false } }) {
          Text("Cosmetics you can’t yet afford wait here until your balance reaches them.", tableName: "Hero")
            .shadowFont(.footnote)
            .foregroundStyle(ShadowColor.textSecondary)
        }
      }
      ForEach(model.withdrawnPurchases, id: \.cosmetic) { withdrawn in
        ShadowCallout(
          Text("Couldn’t unlock ‘\(HeroCatalogue.name(of: withdrawn.cosmetic))’ — undone", tableName: "Hero"),
          message: WritingErrors.headline(for: withdrawn.refusal).map { Text(verbatim: $0) }, intent: .warning,
          dismiss: ShadowCalloutDismiss(Text("Dismiss", tableName: "Hero")) { model.acknowledge(withdrawn) },
          identifier: HeroAccessibilityID.cosmeticsWithdrawn(withdrawn.cosmetic.rawValue)
        )
      }
      ShadowAdaptiveColumns {
        ForEach(offers, id: \.standing.id) { item in card(item.standing, offer: item.offer) }
      }
    }
    .sheet(item: $confirming) { offer in
      unlockSheet(offer.cosmetic)
    }
  }

  private func unlockSheet(_ cosmetic: CosmeticID) -> some View {
    Text("Unlock \(HeroCatalogue.name(of: cosmetic)) for \(HeroCopy.coins(cosmetic.priceCoins ?? 0))? You have \(deck.coins).", tableName: "Hero")
      .shadowFont(.body)
      .foregroundStyle(ShadowColor.textSecondary)
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(Spacing.space4)
      .shadowFittedDetents()
      .shadowSheetStyle(.form)
      .shadowSheetHeader(
        Text("Unlock \(HeroCatalogue.name(of: cosmetic))", tableName: "Hero"),
        contentInsets: .none, cancel: ShadowSheetCancel(Text("Cancel", tableName: "Hero"), identifier: HeroAccessibilityID.cosmeticsUnlockDialogCancel) { confirming = nil },
        confirm: ShadowSheetConfirm(Text("Unlock", tableName: "Hero"), submitShortcut: true, identifier: HeroAccessibilityID.cosmeticsUnlockDialogUnlock) {
          confirming = nil
          Task { await model.unlock(cosmetic) }
        })
  }

  private func card(_ standing: CosmeticStanding, offer: CosmeticOffer) -> some View {
    let isEquipped = offer == .equipped || offer == .starter(equipped: true)
    let owned = isEquipped || offer == .owned
    return ShadowCard {
      VStack(alignment: .leading, spacing: Spacing.space2) {
        HStack(spacing: Spacing.space2) {
          Image(systemName: HeroCatalogue.symbol(of: standing.id))
            .foregroundStyle(owned ? ShadowColor.accentText : ShadowColor.textTertiary)
            .accessibilityHidden(true)
          Text(verbatim: HeroCatalogue.name(of: standing.id)).shadowFont(.headline).foregroundStyle(ShadowColor.textPrimary)
          if isEquipped {
            ShadowBadge(Text("Equipped", tableName: "Hero"), intent: .info).accessibilityIdentifier(HeroAccessibilityID.cosmeticsEquipped(standing.id.rawValue))
          }
        }
        Text(verbatim: HeroCatalogue.note(of: standing.id)).shadowFont(.caption).foregroundStyle(ShadowColor.textSecondary)
        if !isEquipped {
          action(standing.id, offer: offer).accessibilityIdentifier(HeroAccessibilityID.cosmeticsAction(standing.id.rawValue))
        }
      }
    }
  }

  @ViewBuilder
  private func action(_ cosmetic: CosmeticID, offer: CosmeticOffer) -> some View {
    switch offer {
    case .starter(equipped: false):
      Text("Starter crest", tableName: "Hero").shadowFont(.caption).foregroundStyle(ShadowColor.textSecondary)
    case .equipped, .starter(equipped: true):
      EmptyView()
    case .owned:
      Button {
        Task { await model.equip(cosmetic) }
      } label: {
        Text("Equip", tableName: "Hero")
      }
      .buttonStyle(.shadowBordered)
      .disabled(model.pending != nil)
    case .affordable(let price):
      Button {
        confirming = UnlockOffer(cosmetic: cosmetic)
      } label: {
        Text("Unlock for \(HeroCopy.coins(price))", tableName: "Hero")
      }
      .buttonStyle(.shadowBordered)
      .disabled(model.pending != nil)
    case .short(let shortfall):
      Text("\(shortfall) more coins", tableName: "Hero").shadowFont(.caption).foregroundStyle(ShadowColor.textSecondary)
    case .achievementOnly:
      Text("Comes with an achievement", tableName: "Hero").shadowFont(.caption).foregroundStyle(ShadowColor.textSecondary)
    }
  }
}
