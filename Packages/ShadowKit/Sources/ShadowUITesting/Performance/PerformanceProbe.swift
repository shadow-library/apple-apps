#if os(iOS)
  import Foundation
  import XCTest

  /// The shared measures of the apps' performance tests. They run only on request, since a budget means nothing beside parallel simulators or builds.
  public enum PerformanceProbe {
    public static let runVariable = "SHADOW_PERFORMANCE_RUN"

    private typealias ListPIDs = @convention(c) (UnsafeMutableRawPointer?, Int32) -> Int32
    private typealias PIDPath = @convention(c) (Int32, UnsafeMutableRawPointer?, UInt32) -> Int32
    private typealias PIDUsage = @convention(c) (Int32, Int32, UnsafeMutableRawPointer?) -> Int32

    private static let usageFlavor: Int32 = 2
    private static let usageBytes = 512
    /// `ri_phys_footprint` of `rusage_info_v2`: after the 16-byte UUID and seven 64-bit counters.
    private static let footprintOffset = 72

    @MainActor
    public static func requireRun() throws {
      guard ProcessInfo.processInfo.environment[runVariable] == "1" else {
        throw XCTSkip("Performance budgets run only on request: pass TEST_RUNNER_\(runVariable)=1 to xcodebuild, on an otherwise idle machine")
      }
      try XCTSkipUnless(UITestDevice.current.kind == .phone, "The budgets were measured on the iPhone simulator")
    }

    public static func seconds(_ work: () throws -> Void) rethrows -> TimeInterval {
      let start = ProcessInfo.processInfo.systemUptime
      try work()
      return ProcessInfo.processInfo.systemUptime - start
    }

    @MainActor
    public static func waitUntilHittable(_ element: XCUIElement, timeout: TimeInterval) -> Bool {
      let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true AND hittable == true"), object: element)
      return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }

    /// Prints and attaches every sample before judging the median, so a failed run still says what it measured.
    @MainActor
    public static func check(
      _ name: String, _ values: [Double], below budget: Double, unit: String, in testCase: XCTestCase, file: StaticString = #filePath, line: UInt = #line
    ) {
      guard !values.isEmpty else { return XCTFail("\(name) has no sample", file: file, line: line) }
      let sorted = values.sorted()
      let median = (sorted[(sorted.count - 1) / 2] + sorted[sorted.count / 2]) / 2
      let samples = values.map { String(format: "%.2f", $0) }.joined(separator: ", ")
      let report = "PERF \(name): median \(String(format: "%.2f", median)) \(unit), budget \(budget) \(unit), samples [\(samples)]"
      print(report)
      let attachment = XCTAttachment(string: report)
      attachment.name = name
      attachment.lifetime = .keepAlways
      testCase.add(attachment)
      XCTAssertLessThan(median, budget, report, file: file, line: line)
    }

    /// The simulator's apps are host processes, so the runner can read the footprint Xcode's memory gauge shows; XCTest's metric records it but returns nothing.
    public static func footprintMegabytes(ofApp name: String) throws -> Double {
      let device = try XCTUnwrap(ProcessInfo.processInfo.environment["SIMULATOR_UDID"], "the footprint is read only on a simulator")
      let list = try symbol("proc_listallpids", as: ListPIDs.self)
      let path = try symbol("proc_pidpath", as: PIDPath.self)
      let usage = try symbol("proc_pid_rusage", as: PIDUsage.self)
      var pids = [Int32](repeating: 0, count: 16_384)
      let count = pids.withUnsafeMutableBytes { list($0.baseAddress, Int32($0.count)) }
      var found: [Int32] = []
      for pid in pids.prefix(max(0, Int(count))) {
        var buffer = [UInt8](repeating: 0, count: 4_096)
        let length = buffer.withUnsafeMutableBytes { path(pid, $0.baseAddress, UInt32($0.count)) }
        guard length > 0 else { continue }
        let executable = String(decoding: buffer.prefix(Int(length)), as: UTF8.self)
        if executable.contains(device), executable.hasSuffix("/\(name).app/\(name)") { found.append(pid) }
      }
      XCTAssertEqual(found.count, 1, "exactly one \(name) process runs on this simulator")
      let pid = try XCTUnwrap(found.first)
      var info = [UInt8](repeating: 0, count: usageBytes)
      let status = info.withUnsafeMutableBytes { usage(pid, usageFlavor, $0.baseAddress) }
      XCTAssertEqual(status, 0, "the process's usage is readable")
      return Double(info.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: footprintOffset, as: UInt64.self) }) / 1_048_576
    }

    private static func symbol<Function>(_ name: String, as type: Function.Type) throws -> Function {
      let everyImage = UnsafeMutableRawPointer(bitPattern: -2)
      return unsafeBitCast(try XCTUnwrap(dlsym(everyImage, name), "\(name) is not available"), to: type)
    }
  }
#endif
