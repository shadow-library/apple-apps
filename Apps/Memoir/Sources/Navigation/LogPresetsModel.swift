import Foundation
import MemoirCore
import Observation
import ShadowAppShell

@MainActor
@Observable
final class LogPresetsModel {
  let feed = MoneyFeed<[ExpensePresetEntry]>()
  let logger: ExpensePresetLogger
  @ObservationIgnored private let context: MemoirScreenContext

  init(context: MemoirScreenContext) {
    self.context = context
    logger = ExpensePresetLogger(context: context)
  }

  func shown(in map: MemoirNavigationMap) -> [ExpensePresetEntry] {
    guard map.shows(.money) else { return [] }
    return feed.state.value ?? []
  }

  func run() async {
    defer { feed.stop() }
    await feed.consume(ExpensePresetReads.observe(in: context.stores))
  }
}
