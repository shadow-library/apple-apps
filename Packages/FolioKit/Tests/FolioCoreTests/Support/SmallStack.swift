import Foundation
import Synchronization
import Testing

/// Runs work on the stack of a worker thread on every Apple system, the smallest the app has. A test's own thread can have a larger one: on Linux it has.
enum SmallStack {
  static let bytes = 512 * 1024

  static func run<Value: Sendable>(_ work: @escaping @Sendable () throws -> Value) throws -> Value {
    let result = Mutex<Result<Value, any Error>?>(nil)
    let done = DispatchSemaphore(value: 0)
    let thread = Thread {
      let value = Result { try work() }
      result.withLock { $0 = value }
      done.signal()
    }
    thread.stackSize = bytes
    thread.start()
    done.wait()
    return try #require(result.withLock { $0 }).get()
  }
}
