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
  private struct AccessDraft {
    let address: SourceURL
    var form: SourceAccessForm
  }

  let sources = ReadObserver<[CatalogSourceSummary]>()
  var adding = false
  var removing: CatalogSourceSummary?
  var failure: PresentedError?
  private(set) var facts: [UUID: SourceFacts] = [:]
  private(set) var credentials: [UUID: CredentialState] = [:]
  private var addresses: [UUID: SourceURL] = [:]
  private var drafts: [UUID: AccessDraft] = [:]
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

  func loadFacts(_ source: CatalogSourceSummary) async {
    reload(source)
    guard let index = try? await service.index(of: source.id) else { return }
    facts[source.id] = SourceFacts(count: index.count, contact: index.contact)
  }

  func refresh(_ source: CatalogSourceSummary) async {
    guard !refreshing.contains(source.id) else { return }
    refreshing.insert(source.id)
    defer { refreshing.remove(source.id) }
    do {
      _ = try await service.refresh(source)
      refreshFailures[source.id] = nil
      await loadFacts(current(source))
    } catch {
      guard !CatalogErrors.isCancellation(error) else { return }
      let now = current(source)
      reload(now)
      guard now.url == source.url else { return }
      refreshFailures[source.id] = CatalogErrors.presented(error)
    }
  }

  /// The code of a refusal the page's Access section already explains, so it is not explained twice.
  func accessRefusal(of source: UUID) -> String? {
    guard credentials[source] == .elsewhere, let code = refreshFailures[source]?.detail, code == CatalogError.credentialForAnotherAddress.code else { return nil }
    return code
  }

  func needsAttention(_ source: UUID) -> Bool {
    refreshFailures[source] != nil || credentials[source] == .elsewhere || credentials[source] == .damaged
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

  func accessForm(of source: CatalogSourceSummary) -> SourceAccessForm {
    guard let draft = drafts[source.id], draft.address == source.url else { return SourceAccessForm() }
    return draft.form
  }

  func edit(_ form: SourceAccessForm, of source: CatalogSourceSummary) {
    drafts[source.id] = AccessDraft(address: source.url, form: form)
  }

  func forgetAccessForm(of source: UUID) {
    drafts[source] = nil
  }

  /// Sync may have changed the address while a refresh ran.
  private func current(_ source: CatalogSourceSummary) -> CatalogSourceSummary {
    self.source(source.id) ?? source
  }

  private func reload(_ source: CatalogSourceSummary) {
    if drafts[source.id]?.address != source.url { drafts[source.id] = nil }
    if addresses[source.id] != source.url { refreshFailures[source.id] = nil }
    addresses[source.id] = source.url
    show(service.credentialState(of: source), for: source.id)
  }

  /// The state decides which fields are on screen, so what was typed for the last one would stay unseen in the form, and the last failure may no longer hold.
  private func show(_ state: CredentialState, for source: UUID) {
    if credentials[source] != state {
      drafts[source]?.form.forgetTyped()
      refreshFailures[source] = nil
    }
    credentials[source] = state
  }

  func save(_ credential: CatalogCredential, for source: CatalogSourceSummary) -> Bool {
    do {
      try service.saveCredential(credential, for: source)
      drafts[source.id] = nil
      show(CredentialState(credential), for: source.id)
      refreshFailures[source.id] = nil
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
      addresses[source.id] = nil
      drafts[source.id] = nil
      refreshFailures[source.id] = nil
      return true
    } catch {
      failure = CatalogErrors.presented(error)
      return false
    }
  }
}
