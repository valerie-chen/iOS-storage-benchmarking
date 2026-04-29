import Foundation

/// Performs no I/O. Measures the benchmarking loop overhead so you can identify the measurement
/// floor — any result in a real backend above this value is attributable to actual storage I/O.
final class NoOpBackend: StorageBackend {
    let name = "noop"
    func setup(in directory: URL) throws {}
    func write(_ data: Data, flushMode: FlushMode) throws {}
    func teardown() throws {}
}
