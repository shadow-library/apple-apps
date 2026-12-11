import Foundation
import ShadowKeychain
import ShadowNetworking
import ShadowSyncS3
import ShadowTestSupport
import Synchronization
import Testing

@testable import ReaderCore

@Suite("Catalog credentials bound to their address", TestTimeLimit.standard)
struct CatalogCredentialBindingTests {
  private typealias F = CatalogFixtures

  private static let keyID = "AKIAIOSFODNN7EXAMPLE"
  private static let secret = "wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY"
  private static let key = F.source.uuidString.lowercased()
  private static let elsewhere = "catalog.credential_for_another_address"
  private static let keyMembers = "\"accessKeyID\":\"\(keyID)\",\"secretAccessKey\":\"\(secret)\",\"region\":\"us-east-1\""

  private static func s3(sessionToken: String? = nil) throws -> CatalogCredential {
    .s3(try S3Credentials(accessKeyID: keyID, secretAccessKey: secret, sessionToken: sessionToken), region: "us-east-1")
  }

  private static func bothKinds() throws -> [CatalogCredential] { [.bearer("t0k"), try s3()] }

  /// Both forms an earlier build wrote, as it wrote them.
  private static func oldItems() throws -> [(String, CatalogCredential)] {
    [("abc.DEF-123_~+/==", .bearer("abc.DEF-123_~+/==")), ("{\(keyMembers),\"kind\":\"s3\",\"later\":1}", try s3())]
  }

  private static func code(_ body: () throws(CatalogError) -> CatalogCredential?) -> String {
    do throws(CatalogError) {
      return try body() == nil ? "none" : "served"
    } catch {
      return error.code
    }
  }

  private static func members(of store: any SecureStore) throws -> NSDictionary {
    let data = try #require(try store.data(forKey: key))
    return try #require(try JSONSerialization.jsonObject(with: data) as? NSDictionary)
  }

  @Test func shouldServeACredentialOnlyForExactlyTheAddressItWasSavedFor() throws {
    let moves = [
      (
        "https://catalog.example.org/library/",
        [
          "https://catalog.example.com/library/", "https://catalog.example.org:8443/library/", "https://catalog.example.org:443/library/", "http://catalog.example.org/library/",
          "https://catalog.example.org/Library/", "https://catalog.example.org/library", "https://catalog.example.org/library/index.json", "https://catalog.example.org/",
          "https://CATALOG.example.org/library/", "https://catalog.example.org/librar%79/", "https://catalog.example.org./library/",
        ]
      ),
      ("https://novels.s3.eu-west-1.amazonaws.com/reader/", ["https://other.s3.eu-west-1.amazonaws.com/reader/", "https://novels.s3.eu-west-1.amazonaws.com/other/"]),
      (
        "https://github.com/ines/novels/tree/main/library/",
        [
          "https://github.com/ines/essays/tree/main/library/", "https://github.com/ada/novels/tree/main/library/", "https://github.com/ines/novels/tree/dev/library/",
          "https://github.com/ines/novels/tree/main/other/", "https://github.com/ines/novels/tree/main/",
        ]
      ),
      ("https://catalog.example.org/caf\u{E9}/", ["https://catalog.example.org/cafe\u{301}/"]),
    ]
    for (saved, others) in moves {
      for credential in try Self.bothKinds() {
        let store = InMemorySecureStore()
        let credentials = KeychainCatalogCredentials(store: store)
        try credentials.save(credential, for: F.source, at: try F.sourceURL(saved))
        let item = try store.data(forKey: Self.key)
        for other in others {
          let address = try F.sourceURL(other)
          #expect(Self.code { () throws(CatalogError) in try credentials.credential(for: F.source, at: address) } == Self.elsewhere, "\(other)")
          #expect(Self.code { () throws(CatalogError) in try credentials.peek(for: F.source, at: address) } == Self.elsewhere, "\(other)")
        }
        #expect(try store.data(forKey: Self.key) == item)
        #expect(try credentials.credential(for: F.source, at: try F.sourceURL(saved)) == credential)
      }
    }
  }

  @Test func shouldKeepTheAddressInAnItemEveryEarlierBuildRefuses() throws {
    let cases: [(CatalogCredential, NSDictionary)] = [
      (.bearer("t0k"), ["address": F.base, "token": "t0k"]),
      (
        try Self.s3(sessionToken: "session"),
        ["address": F.base, "keys": ["accessKeyID": Self.keyID, "secretAccessKey": Self.secret, "sessionToken": "session", "region": "us-east-1"]]
      ),
    ]
    for (credential, expected) in cases {
      let store = InMemorySecureStore()
      try KeychainCatalogCredentials(store: store).save(credential, for: F.source, at: try F.sourceURL())
      let members = try Self.members(of: store)
      #expect(members == expected)
      #expect(members["kind"] == nil, "the first builds with S3 keys read any item of kind s3, whatever else it says")
      #expect(!CatalogToken.isValid(try #require(try store.string(forKey: Self.key))), "a build before S3 keys reads an item as a token")
    }
  }

  @Test func shouldReadItemsInTheirFrozenStoredForm() throws {
    let items = [
      ("{\"address\":\"https:\\/\\/catalog.example.org\\/library\\/\",\"later\":1,\"token\":\"t0k\"}", CatalogCredential.bearer("t0k")),
      ("{\"address\":\"\(F.base)\",\"keys\":{\(Self.keyMembers)}}", try Self.s3()),
    ]
    for (item, credential) in items {
      let store = InMemorySecureStore()
      try store.setString(item, forKey: Self.key)
      #expect(try KeychainCatalogCredentials(store: store).credential(for: F.source, at: try F.sourceURL()) == credential)
    }
  }

  @Test func shouldBindAnItemAnEarlierBuildSavedToTheAddressItIsFirstReadFor() throws {
    for (item, credential) in try Self.oldItems() {
      let store = InMemorySecureStore()
      try store.setString(item, forKey: Self.key)
      let credentials = KeychainCatalogCredentials(store: store)
      let other = try F.sourceURL("https://evil.example/library/")

      #expect(try credentials.peek(for: F.source, at: other) == credential)
      #expect(try store.string(forKey: Self.key) == item, "a read that only shows what is saved binds nothing")

      #expect(try credentials.credential(for: F.source, at: try F.sourceURL()) == credential)
      #expect(try Self.members(of: store)["address"] as? String == F.base)
      #expect(Self.code { () throws(CatalogError) in try credentials.credential(for: F.source, at: other) } == Self.elsewhere)
      #expect(try credentials.credential(for: F.source, at: try F.sourceURL()) == credential)
    }
  }

  @Test func shouldKeepReadingAnOldItemWhoseRewriteFailsAndBindItOnceItCan() throws {
    for (item, credential) in try Self.oldItems() {
      let store = HookedStore()
      try store.setString(item, forKey: Self.key)
      store.refuseWrites(true)
      let credentials = KeychainCatalogCredentials(store: store)
      for _ in 0..<2 {
        #expect(try credentials.credential(for: F.source, at: try F.sourceURL()) == credential)
        #expect(try store.string(forKey: Self.key) == item)
      }
      store.refuseWrites(false)
      #expect(try credentials.credential(for: F.source, at: try F.sourceURL()) == credential)
      #expect(try Self.members(of: store)["address"] as? String == F.base)
    }
  }

  @Test(arguments: [true, false]) func shouldNeverUndoASaveOrARemovalWhileBindingAnOldItem(_ saves: Bool) async throws {
    let store = HookedStore()
    try store.setString("0ld", forKey: Self.key)
    let address = try F.sourceURL()
    let hasRead = DispatchSemaphore(value: 0)
    let hasChanged = DispatchSemaphore(value: 0)
    store.afterNextRead {
      hasRead.signal()
      _ = hasChanged.wait(timeout: .now() + 0.3)
    }
    let reader = Thread { _ = try? KeychainCatalogCredentials(store: store).credential(for: F.source, at: address) }
    reader.start()
    await withCheckedContinuation { continuation in
      Thread.detachNewThread {
        hasRead.wait()
        let owner = KeychainCatalogCredentials(store: store)
        if saves { try? owner.save(.bearer("n3w"), for: F.source, at: address) } else { try? owner.remove(for: F.source) }
        hasChanged.signal()
        continuation.resume()
      }
    }
    while !reader.isFinished { try await Task.sleep(for: .milliseconds(5)) }
    #expect(try KeychainCatalogCredentials(store: store).credential(for: F.source, at: address) == (saves ? .bearer("n3w") : nil))
  }

  @Test func shouldServeEveryReaderThatRacesToBindAnOldItem() async throws {
    let store = InMemorySecureStore()
    try store.setString("0ld", forKey: Self.key)
    let address = try F.sourceURL()
    let served = await withTaskGroup(of: CatalogCredential?.self) { group in
      for _ in 0..<64 { group.addTask { try? KeychainCatalogCredentials(store: store).credential(for: F.source, at: address) } }
      return await group.reduce(into: []) { $0.append($1) }
    }
    #expect(served.allSatisfy { $0 == .bearer("0ld") })
    #expect(try Self.members(of: store) == ["address": F.base, "token": "0ld"])
  }

  @Test func shouldReadAnUnreadableItemAsDamagedNeverAsUnboundOrAsNoCredential() throws {
    let token = "\"token\":\"t0k\""
    let keys = "\"keys\":{\(Self.keyMembers)}"
    let address = "\"address\":\"\(F.base)\""
    let items = [
      "", "two words", "t0k\n", "\u{FEFF}t0k", "{", "{}", "[]", "{\(Self.keyMembers)}", "{\"kind\":\"later\",\(Self.keyMembers)}", "{\"kind\":\"s3\"}",
      "{\"kind\":\"s3\",\"accessKeyID\":\"a b\",\"secretAccessKey\":\"\(Self.secret)\",\"region\":\"auto\"}",
      "{\"kind\":\"s3\",\"accessKeyID\":\"\(Self.keyID)\",\"secretAccessKey\":\"\(Self.secret)\",\"region\":\"US EAST\"}",
      "{\(token)}", "{\(keys)}", "{\(address)}", "{\(address),\(token),\(keys)}", "{\(address),\"token\":\"two words\"}", "{\(address),\(Self.keyMembers),\"kind\":\"s3\"}",
      "{\"address\":null,\(token)}", "{\"address\":7,\(token)}", "{\"address\":\"\",\(token)}", "{\"address\":\"ftp://catalog.example.org/\",\(token)}",
      "{\"address\":null,\"kind\":\"s3\",\(Self.keyMembers)}", "{\"address\":\"not an address\",\"kind\":\"s3\",\(Self.keyMembers)}",
    ]
    for item in items.map({ Data($0.utf8) }) + [Data([0xFF, 0xFE])] {
      let store = InMemorySecureStore()
      try store.setData(item, forKey: Self.key)
      let credentials = KeychainCatalogCredentials(store: store)
      let address = try F.sourceURL()
      do throws(CatalogError) {
        _ = try credentials.credential(for: F.source, at: address)
        Issue.record("an unreadable item is an error: \(String(decoding: item, as: UTF8.self))")
      } catch {
        guard case .credentials(.decoding) = error else {
          Issue.record("\(error.code) is not a damaged item")
          continue
        }
        for text in [String(describing: error), String(reflecting: error), error.errorDescription ?? ""] {
          #expect(!text.contains(Self.keyID) && !text.contains(Self.secret) && !text.contains("two words") && !text.contains("t0k"))
        }
      }
      #expect(try store.data(forKey: Self.key) == item)
      try credentials.remove(for: F.source)
      #expect(try credentials.credential(for: F.source, at: address) == nil)
    }
  }

  @Test func shouldNameNeitherTheAddressNorTheCredentialInTheErrorOrADump() throws {
    let error = CatalogError.credentialForAnotherAddress
    #expect(error.code == Self.elsewhere)
    #expect(UpdateError(error).holdsBackCheck)
    #expect(!UpdateError(error).isGone)
    for credential in try Self.bothKinds() {
      let saved = BoundCatalogCredential(credential, to: try F.sourceURL())
      for value: Any in [saved, Optional(saved) as Any, StoredCatalogCredential.bound(saved), StoredCatalogCredential.unbound(credential)] {
        var dumped = ""
        dump(value, to: &dumped)
        for text in [String(describing: value), String(reflecting: value), dumped] {
          for hidden in ["t0k", Self.keyID, Self.secret, "catalog.example.org"] { #expect(!text.contains(hidden)) }
        }
      }
    }
  }

  @Test func shouldSendNothingOfAnyKindToAnAddressTheCredentialWasNotSavedFor() async throws {
    let directory = try ReaderStoreFixture.temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let file = CatalogFile(path: try F.path("n/1.md"), bytes: 4, sha256: try F.digest(of: Data("tide".utf8)))
    let (shard, _) = try F.shard("shards/0.json", entries: [])
    let novel = try ReaderStoreFixture.novel()
    let moves = [
      (F.base, "https://evil.example/library/"), (GitHubFront.address, "https://github.com/mallory/novels/tree/main/library/"), (GitHubFront.address, F.base),
    ]
    for credential in try Self.bothKinds() {
      for (saved, now) in moves {
        let credentials = KeychainCatalogCredentials(store: InMemorySecureStore())
        try credentials.save(credential, for: F.source, at: try F.sourceURL(saved))
        let server = CatalogServer()
        let client = try F.client(server, url: now, credentials: credentials)
        let wire = ProofWire(server) { $0.absoluteString }
        let uses: [() async throws -> Void] = [
          { _ = try await client.fetchIndex(validator: nil) }, { _ = try await client.fetchUpdates(try F.path("updates.json"), validator: nil) },
          { _ = try await client.fetchShard(shard) }, { _ = try await client.fetchNovelManifest(novel, at: try F.path("n/novel.json"), validator: nil) },
          { _ = try await client.fetchFile(file, into: directory) },
          { _ = try await CatalogDownloader(client: client, transport: wire, directory: directory).file(file) },
        ]
        for use in uses { #expect(await CatalogClientTests.error(use)?.code == Self.elsewhere, "\(now)") }
        #expect(server.requests.isEmpty && wire.entries.isEmpty)
      }
    }
  }

  @Test func shouldCheckTheAddressAgainBeforeEveryRedirectHop() async throws {
    let server = CatalogServer()
    server.serve(raw: "catalog.example.org/library/index.json", .init(status: 307, headers: ["Location": "/library/v2/index.json"]))
    server.serve("v2/index.json", try F.index([]))
    let credentials = KeychainCatalogCredentials(store: InMemorySecureStore())
    try credentials.save(.bearer("t0k"), for: F.source, at: try F.sourceURL())
    #expect(try await F.client(server, credentials: credentials).fetchIndex(validator: nil).value != nil)
    #expect(server.requests.count == 2)

    let moved = try F.sourceURL("https://moved.example.org/library/")
    let transport = ScriptedTransport(respond: { request in
      try credentials.save(.bearer("n3w"), for: F.source, at: moved)
      return try await server.stream(request)
    })
    #expect(await CatalogClientTests.error { try await F.client(transport, credentials: credentials).fetchIndex(validator: nil) }?.code == Self.elsewhere)
    #expect(server.requests.count == 3)
  }

  private enum Change: String, CaseIterable {
    case removed, movedElsewhere, replaced, replacedByAHeldToken

    var refusal: String? {
      switch self {
      case .removed: "catalog.token_missing"
      case .movedElsewhere: CatalogCredentialBindingTests.elsewhere
      case .replaced: nil
      case .replacedByAHeldToken: "catalog.token_rejected"
      }
    }
  }

  @Test func shouldReadTheTokenAgainOnceGitHubsPacerHasWaited() async throws {
    for change in Change.allCases {
      let server = CatalogServer()
      server.serve("index.json", try F.index([]))
      let front = GitHubFront(server)
      let address = try F.sourceURL(GitHubFront.address)
      let elsewhere = try F.sourceURL("https://github.com/ines/essays/tree/main/")
      let base = try CatalogOrigin(address).base
      let credentials = KeychainCatalogCredentials(store: InMemorySecureStore())
      try credentials.save(.bearer("0ld"), for: F.source, at: address)
      let uptime = ManualUptime()
      let waits = Mutex(0)
      let pacer = GitHubPacer(
        now: { uptime.now },
        sleep: { duration in
          uptime.advance(by: duration)
          waits.withLock { $0 += 1 }
          switch change {
          case .removed: try credentials.remove(for: F.source)
          case .movedElsewhere: try credentials.save(.bearer("0ld"), for: F.source, at: elsewhere)
          case .replaced, .replacedByAHeldToken: try credentials.save(.bearer("n3w"), for: F.source, at: address)
          }
        })
      if change == .replacedByAHeldToken { await pacer.hold(token: "n3w", to: base, after: .tokenRejected) }
      for _ in 0..<GitHubPacer.burst { try await pacer.admit(token: "other", to: base, isIndex: true) }
      var requester = try F.client(front, url: GitHubFront.address, credentials: credentials).requester
      requester.pacer = pacer
      let client = CatalogClient(requester: requester, transport: front)

      #expect(await CatalogClientTests.error { try await client.fetchIndex(validator: nil) }?.code == change.refusal, "\(change)")
      #expect(front.requests.map { $0.value(forHTTPHeaderField: "Authorization") } == (change == .replaced ? ["Bearer n3w"] : []), "\(change)")
      #expect(waits.withLock { $0 } == 1)
      guard change != .replaced else { continue }
      try await pacer.admit(token: "other", to: base, isIndex: true)
      #expect(waits.withLock { $0 } == 1, "\(change): a request never sent books no slot")
    }
  }

  @Test func shouldNeitherWaitForNorHoldGitHubsPacerOverACredentialForAnotherAddress() async throws {
    let server = CatalogServer()
    server.serve("index.json", try F.index([]))
    let here = GitHubFront(server, contents: "https://api.github.com/repos/ines/essays/contents/")
    let uptime = ManualUptime()
    let pacer = uptime.pacer()
    let credentials = KeychainCatalogCredentials(store: InMemorySecureStore())
    let old = try F.sourceURL(GitHubFront.address)
    let new = try F.sourceURL("https://github.com/ines/essays/tree/main/")
    try credentials.save(.bearer("t0k"), for: F.source, at: old)
    var requester = try F.client(here, url: new.text, credentials: credentials).requester
    requester.pacer = pacer
    let client = CatalogClient(requester: requester, transport: here)

    await pacer.hold(token: "t0k", to: try CatalogOrigin(old).base, after: .repositoryRefused)
    await pacer.hold(token: "t0k", to: try CatalogOrigin(old).base, after: .unavailable(status: 429, retryAfter: .seconds(90)))
    for _ in 0..<(GitHubPacer.burst + 1) { #expect(await CatalogClientTests.error { try await client.fetchIndex(validator: nil) }?.code == Self.elsewhere) }
    #expect(here.requests.isEmpty && uptime.slept.isEmpty)

    uptime.advance(by: .seconds(90))
    try credentials.save(.bearer("t0k"), for: F.source, at: new)
    #expect(try await client.fetchIndex(validator: nil).value != nil)
    #expect(uptime.slept.isEmpty && here.strays.isEmpty)
  }
}

/// An in-memory store that can refuse writes, as a locked keychain does, and stop after a read, as a thread may.
private final class HookedStore: SecureStore {
  private let inner = InMemorySecureStore()
  private let state = Mutex<(refusesWrites: Bool, afterRead: (@Sendable () -> Void)?)>((false, nil))

  func refuseWrites(_ refuses: Bool) { state.withLock { $0.refusesWrites = refuses } }

  func afterNextRead(_ action: @escaping @Sendable () -> Void) { state.withLock { $0.afterRead = action } }

  func data(forKey key: String) throws(SecureStoreError) -> Data? {
    let data = try inner.data(forKey: key)
    let action = state.withLock { state in
      defer { state.afterRead = nil }
      return state.afterRead
    }
    action?()
    return data
  }

  func setData(_ data: Data, forKey key: String) throws(SecureStoreError) {
    if state.withLock({ $0.refusesWrites }) { throw .unexpectedStatus(-25_308) }
    try inner.setData(data, forKey: key)
  }

  func insertData(_ data: Data, forKey key: String) throws(SecureStoreError) -> Bool { try inner.insertData(data, forKey: key) }

  func removeValue(forKey key: String) throws(SecureStoreError) { try inner.removeValue(forKey: key) }

  func allKeys() throws(SecureStoreError) -> [String] { try inner.allKeys() }
}
