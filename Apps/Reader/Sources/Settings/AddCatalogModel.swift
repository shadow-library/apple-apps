import Foundation
import Observation
import ReaderCore
import ShadowAppShell

nonisolated struct CatalogProbe: Equatable, Sendable {
  let url: SourceURL
  let name: String
  let contact: String
  let count: Int
}

enum AddCatalogTest: Equatable {
  case idle
  case testing
  case passed(CatalogProbe)
  case failed(PresentedError)
}

@Observable
final class AddCatalogModel {
  var address = "" {
    didSet { if address != oldValue { resetTest() } }
  }
  var name = ""
  var token = "" {
    didSet { if token != oldValue { resetTest() } }
  }
  private(set) var test = AddCatalogTest.idle
  private(set) var isAdding = false
  private(set) var addFailure: PresentedError?
  @ObservationIgnored private let service: CatalogService
  @ObservationIgnored private var probe: Task<Void, Never>?
  @ObservationIgnored private var probedToken: String?

  init(service: CatalogService) {
    self.service = service
  }

  var parsedAddress: Result<SourceURL, CatalogAddressProblem> { CatalogAddress.parse(address) }

  var addressProblem: CatalogAddressProblem? {
    guard case .failure(let problem) = parsedAddress, problem != .empty else { return nil }
    return problem
  }

  var tokenInput: CatalogTokenInput { CatalogTokenInput(token) }

  var passed: CatalogProbe? {
    guard case .passed(let probe) = test else { return nil }
    return probe
  }

  var resolvedName: String {
    let typed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    return typed.isEmpty ? passed?.name.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" : typed
  }

  var canTest: Bool {
    guard case .success = parsedAddress, tokenInput != .invalid else { return false }
    return test != .testing && !isAdding
  }

  var canAdd: Bool { passed != nil && !resolvedName.isEmpty && !isAdding }

  func runTest() {
    guard canTest, case .success(let url) = parsedAddress else { return }
    let token = tokenInput.token
    probe?.cancel()
    test = .testing
    probe = Task {
      do {
        let index = try await service.probe(url, token: token)
        guard !Task.isCancelled, isCurrent(url: url, token: token) else { return }
        probedToken = token
        test = .passed(CatalogProbe(url: url, name: index.name, contact: index.contact, count: index.count))
      } catch {
        guard !Task.isCancelled, !CatalogErrors.isCancellation(error), isCurrent(url: url, token: token) else { return }
        test = .failed(CatalogErrors.presented(error))
      }
    }
  }

  func cancel() {
    probe?.cancel()
  }

  func add() async -> UUID? {
    guard canAdd, let probe = passed, isCurrent(url: probe.url, token: probedToken) else { return nil }
    let token = probedToken
    isAdding = true
    defer { isAdding = false }
    addFailure = nil
    do {
      return try await service.add(name: resolvedName, url: probe.url, token: token)
    } catch LibraryError.duplicateSource {
      addFailure = PresentedError(headline: String(localized: "This catalog is already in your library.", table: "Settings"), detail: "library.duplicate_source")
    } catch {
      addFailure = CatalogErrors.presented(error)
    }
    return nil
  }

  private func isCurrent(url: SourceURL, token: String?) -> Bool {
    guard case .success(let current) = parsedAddress else { return false }
    return current == url && tokenInput.token == token
  }

  private func resetTest() {
    probe?.cancel()
    probe = nil
    probedToken = nil
    test = .idle
  }
}

extension AddCatalogModel: CustomStringConvertible, CustomReflectable {
  var description: String { "AddCatalogModel(hasAddress: \(!address.isEmpty), hasToken: \(!token.isEmpty))" }

  var customMirror: Mirror { Mirror(self, children: ["hasAddress": !address.isEmpty, "hasName": !name.isEmpty, "hasToken": !token.isEmpty]) }
}
