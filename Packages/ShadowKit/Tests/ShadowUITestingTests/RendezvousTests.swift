import Foundation
import Testing

@testable import ShadowUITesting

@Suite("Rendezvous", TestTimeLimit.quick)
struct RendezvousTests {
  private static func directory() -> URL {
    FileManager.default.temporaryDirectory.appending(path: "shadow-rendezvous-\(UUID().uuidString)", directoryHint: .isDirectory).appending(path: "rendezvous")
  }

  @Test("should write a marker the other device sees")
  func shouldWriteMarkerTheOtherDeviceSees() throws {
    let directory = Self.directory()
    defer { try? FileManager.default.removeItem(at: directory.deletingLastPathComponent()) }
    let signalled = Date(timeIntervalSince1970: 1_795_689_300)
    let mark = try Rendezvous(directory: directory, device: .phone).signal("refund-written", at: signalled)
    #expect(mark == FlowManifest.RendezvousMark(marker: "phone:refund-written", at: signalled))
    #expect(FileManager.default.fileExists(atPath: directory.appending(path: "phone.refund-written.marker").path(percentEncoded: false)))
    let seen = Date(timeIntervalSince1970: 1_795_689_302)
    let observed = try Rendezvous(directory: directory, device: .mac).wait(for: "refund-written", from: .phone, timeout: 1, now: { seen }, sleep: { _ in })
    #expect(observed == FlowManifest.RendezvousMark(marker: "phone:refund-written", at: seen))
  }

  @Test("should wait until the marker arrives")
  func shouldWaitUntilMarkerArrives() throws {
    let directory = Self.directory()
    defer { try? FileManager.default.removeItem(at: directory.deletingLastPathComponent()) }
    let phone = Rendezvous(directory: directory, device: .phone)
    let mac = Rendezvous(directory: directory, device: .mac)
    var polls = 0
    let mark = try mac.wait(
      for: "offline", from: .phone, timeout: 60, now: Date.init,
      sleep: { _ in
        polls += 1
        if polls == 3 { _ = try? phone.signal("offline") }
      })
    #expect(polls == 3)
    #expect(mark.marker == "phone:offline")
  }

  @Test("should time out as a slow sync, not wait for its own device's marker")
  func shouldTimeOut() throws {
    let directory = Self.directory()
    defer { try? FileManager.default.removeItem(at: directory.deletingLastPathComponent()) }
    let mac = Rendezvous(directory: directory, device: .mac)
    _ = try mac.signal("offline")
    var clock = Date(timeIntervalSince1970: 0)
    var sleeps: [TimeInterval] = []
    #expect(throws: FlowError.markerTimedOut(marker: "phone:offline", timeout: 1.2)) {
      try mac.wait(
        for: "offline", from: .phone, timeout: 1.2, now: { clock },
        sleep: { interval in
          sleeps.append(interval)
          clock = clock.addingTimeInterval(interval)
        })
    }
    #expect(Array(sleeps.prefix(2)) == [0.5, 0.5])
    #expect(sleeps.allSatisfy { $0 <= 0.5 })
    #expect(abs(sleeps.reduce(0, +) - 1.2) < 1e-6)
    #expect(FlowError.markerTimedOut(marker: "phone:offline", timeout: 1.2).errorDescription?.hasPrefix("Sync too slow") == true)
  }

  @Test("should refuse a marker name that is not a UI-test name")
  func shouldRefuseInvalidMarkerName() {
    let rendezvous = Rendezvous(directory: Self.directory(), device: .phone)
    #expect(throws: FlowError.invalidMarker("../escape")) { try rendezvous.signal("../escape") }
    #expect(throws: FlowError.invalidMarker("Refund")) { try rendezvous.wait(for: "Refund", from: .mac, timeout: 0, sleep: { _ in }) }
  }
}
