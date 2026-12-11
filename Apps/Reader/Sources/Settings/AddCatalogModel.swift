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

  var isAnswered: Bool {
    switch self {
    case .idle, .testing: false
    case .passed, .failed: true
    }
  }
}

enum CatalogAccess: String, CaseIterable {
  case web
  case s3
  case gitHub = "github"
}

@Observable
final class AddCatalogModel {
  /// Leaving one way of reaching a catalog drops its secrets, so none is sent or kept by another.
  var access = CatalogAccess.web {
    didSet { if access != oldValue { forgetSecrets() } }
  }
  var address = "" {
    didSet { if address != oldValue { resetTest() } }
  }
  var name = ""
  var token = "" {
    didSet { if token != oldValue { resetTest() } }
  }
  var s3 = CatalogS3Form() {
    didSet { if s3 != oldValue { resetTest() } }
  }
  var gitHub = CatalogGitHubForm() {
    didSet { if gitHub != oldValue { resetTest() } }
  }
  private(set) var issue: CatalogFieldIssue?
  private(set) var test = AddCatalogTest.idle
  private(set) var isAdding = false
  private(set) var addFailure: PresentedError?
  @ObservationIgnored private let service: CatalogService
  @ObservationIgnored private var probe: Task<Void, Never>?
  @ObservationIgnored private var probed: CatalogTarget?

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
    let isFilledIn =
      switch access {
      case .web: target != nil
      case .s3: s3.missing.isEmpty
      case .gitHub: gitHub.missing.isEmpty
      }
    return isFilledIn && test != .testing && !isAdding
  }

  var fields: [CatalogField] {
    switch access {
    case .web: [.address, .token]
    case .s3: s3.fields
    case .gitHub: CatalogGitHubForm.fields
    }
  }

  var missing: [CatalogField] {
    switch access {
    case .web: parsedAddress == .failure(.empty) ? [.address] : []
    case .s3: s3.missing
    case .gitHub: gitHub.missing
    }
  }

  var canAdd: Bool { passed != nil && !resolvedName.isEmpty && !isAdding }

  func runTest() {
    guard canTest else { return }
    gitHub = gitHub.spread
    issue = fieldIssue
    guard let target else { return }
    probe?.cancel()
    test = .testing
    probe = Task {
      do {
        let index = try await service.probe(target)
        guard !Task.isCancelled, self.target == target else { return }
        probed = target
        test = .passed(CatalogProbe(url: target.url, name: index.name, contact: index.contact, count: index.count))
      } catch {
        guard !Task.isCancelled, !CatalogErrors.isCancellation(error), self.target == target else { return }
        test = .failed(CatalogErrors.presented(error))
      }
    }
  }

  func cancel() {
    probe?.cancel()
  }

  func forgetSecrets() {
    token = ""
    s3.keys = CatalogKeysInput()
    gitHub.token = ""
    resetTest()
  }

  func add() async -> UUID? {
    guard canAdd, let probed, probed == target else { return nil }
    isAdding = true
    defer { isAdding = false }
    addFailure = nil
    do {
      return try await service.add(name: resolvedName, target: probed)
    } catch LibraryError.duplicateSource {
      addFailure = PresentedError(
        headline: String(localized: "This catalog is already in your library. Its token or keys can be changed in Settings, under Sources.", table: "Settings"),
        detail: "library.duplicate_source")
    } catch {
      addFailure = CatalogErrors.presented(error)
    }
    return nil
  }

  private var target: CatalogTarget? {
    switch access {
    case .web:
      guard case .success(let url) = parsedAddress, tokenInput != .invalid else { return nil }
      return CatalogTarget(url: url, credential: tokenInput.token.map(CatalogCredential.bearer))
    case .s3: return try? s3.target()
    case .gitHub: return try? gitHub.target()
    }
  }

  private var fieldIssue: CatalogFieldIssue? {
    do throws(CatalogFieldIssue) {
      switch access {
      case .web: break
      case .s3: _ = try s3.target()
      case .gitHub: _ = try gitHub.target()
      }
      return nil
    } catch {
      return error
    }
  }

  private func resetTest() {
    probe?.cancel()
    probe = nil
    probed = nil
    issue = nil
    addFailure = nil
    test = .idle
  }
}

extension AddCatalogModel: CustomStringConvertible, CustomReflectable {
  var description: String { "AddCatalogModel(hasAddress: \(!address.isEmpty), hasToken: \(!token.isEmpty), \(s3.keys), \(gitHub))" }

  var customMirror: Mirror { Mirror(self, children: ["hasAddress": !address.isEmpty, "hasName": !name.isEmpty, "hasToken": !token.isEmpty, "keys": s3.keys, "gitHub": gitHub]) }
}
