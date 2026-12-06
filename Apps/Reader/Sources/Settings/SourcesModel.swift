import Foundation
import Observation
import ReaderCore
import ShadowAppShell

nonisolated enum TokenState: Equatable, Sendable {
  case saved
  case absent
  case unreadable

  init(_ hasToken: Bool?) {
    switch hasToken {
    case true?: self = .saved
    case false?: self = .absent
    case nil: self = .unreadable
    }
  }
}

nonisolated struct SourceFacts: Equatable, Sendable {
  let count: Int
  let contact: String
}

@Observable
final class SourcesModel {
  let sources = ReadObserver<[CatalogSourceSummary]>()
  var adding = false
  var removing: CatalogSourceSummary?
  var failure: PresentedError?
  private(set) var facts: [UUID: SourceFacts] = [:]
  private(set) var tokens: [UUID: TokenState] = [:]
  private(set) var refreshing: Set<UUID> = []
  private(set) var refreshFailures: [UUID: PresentedError] = [:]
  @ObservationIgnored let service: CatalogService

  init(service: CatalogService) {
    self.service = service
  }

  var list: [CatalogSourceSummary] { sources.state.value ?? [] }

  func source(_ id: UUID) -> CatalogSourceSummary? {
    list.first { $0.id == id }
  }

  func observe() async {
    let service = service
    await sources.run { service.observeSources() }
  }

  func loadFacts(_ source: UUID) async {
    tokens[source] = TokenState(service.hasToken(source))
    guard let index = try? await service.index(of: source) else { return }
    facts[source] = SourceFacts(count: index.count, contact: index.contact)
  }

  func refresh(_ source: CatalogSourceSummary) async {
    guard !refreshing.contains(source.id) else { return }
    refreshing.insert(source.id)
    defer { refreshing.remove(source.id) }
    do {
      _ = try await service.refresh(source)
      refreshFailures[source.id] = nil
      await loadFacts(source.id)
    } catch {
      guard !CatalogErrors.isCancellation(error) else { return }
      refreshFailures[source.id] = CatalogErrors.presented(error)
    }
  }

  func rename(_ source: UUID, to name: String) async -> Bool {
    do {
      try await service.rename(source, to: name.trimmingCharacters(in: .whitespacesAndNewlines))
      return true
    } catch {
      failure = CatalogErrors.presented(error)
      return false
    }
  }

  func saveToken(_ input: CatalogTokenInput, for source: UUID) -> Bool {
    guard case .valid(let token) = input else { return false }
    do {
      try service.setToken(token, for: source)
      tokens[source] = .saved
      return true
    } catch {
      failure = CatalogErrors.presented(error)
      return false
    }
  }

  func removeToken(for source: UUID) {
    do {
      try service.setToken(nil, for: source)
      tokens[source] = .absent
    } catch {
      failure = CatalogErrors.presented(error)
    }
  }

  func remove(_ source: CatalogSourceSummary) async -> Bool {
    do {
      try await service.remove(source.id)
      facts[source.id] = nil
      tokens[source.id] = nil
      refreshFailures[source.id] = nil
      return true
    } catch {
      failure = CatalogErrors.presented(error)
      return false
    }
  }
}
