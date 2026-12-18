import ShadowStore

extension AccrueReadError {
  /// An observed read fails as the async read of the same model does.
  init(observed error: any Error) {
    switch error {
    case let error as AccrueReadError: self = error
    case let error as StoreError: self.init(error)
    case let error as FinanceError: self = .finance(error)
    default: self = .store(.aborted(error))
    }
  }
}

/// A read model observed through what it reads, rebuilt whenever that changes and emitted only when it differs.
enum ReadObservation {
  static func observe<Source: Sendable & Equatable, Output: Sendable & Equatable>(
    _ store: VaultStore, _ read: @escaping @Sendable (ReadTransaction) throws -> Source, build: @escaping @Sendable (Source) throws -> Output
  ) -> AsyncThrowingStream<Output, any Error> {
    let (stream, continuation) = AsyncThrowingStream<Output, any Error>.makeStream(bufferingPolicy: .bufferingNewest(1))
    let task = Task {
      do {
        var last: Output?
        for try await source in store.observeReads(read) {
          let output = try build(source)
          if output != last { continuation.yield(output) }
          last = output
        }
        continuation.finish()
      } catch {
        continuation.finish(throwing: AccrueReadError(observed: error))
      }
    }
    continuation.onTermination = { @Sendable _ in task.cancel() }
    return stream
  }
}
