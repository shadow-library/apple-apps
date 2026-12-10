import Foundation
import Observation
import ReaderCore
import ShadowAppShell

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
  private(set) var credentials: [UUID: CredentialState] = [:]
  private var accessForms: [UUID: SourceAccessForm] = [:]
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
    show(service.credentialState(of: source), for: source)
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

  func accessForm(of source: UUID) -> SourceAccessForm {
    accessForms[source] ?? SourceAccessForm()
  }

  func edit(_ form: SourceAccessForm, of source: UUID) {
    accessForms[source] = form
  }

  func forgetAccessForm(of source: UUID) {
    accessForms[source] = nil
  }

  /// The state decides which fields are on screen, so what was typed for the last one would stay unseen in the form.
  private func show(_ state: CredentialState, for source: UUID) {
    if credentials[source] != state { accessForms[source]?.forgetTyped() }
    credentials[source] = state
  }

  func save(_ credential: CatalogCredential, for source: UUID) -> Bool {
    do {
      try service.saveCredential(credential, for: source)
      accessForms[source] = nil
      show(CredentialState(credential), for: source)
      refreshFailures[source] = nil
      return true
    } catch {
      failure = CatalogErrors.presented(error)
      return false
    }
  }

  func removeCredential(for source: UUID) {
    do {
      try service.removeCredential(for: source)
      show(.absent, for: source)
      refreshFailures[source] = nil
    } catch {
      failure = CatalogErrors.presented(error)
    }
  }

  func remove(_ source: CatalogSourceSummary) async -> Bool {
    do {
      try await service.remove(source.id)
      facts[source.id] = nil
      credentials[source.id] = nil
      accessForms[source.id] = nil
      refreshFailures[source.id] = nil
      return true
    } catch {
      failure = CatalogErrors.presented(error)
      return false
    }
  }
}
