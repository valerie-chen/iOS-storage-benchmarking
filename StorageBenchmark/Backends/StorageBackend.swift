import Foundation

protocol StorageBackend: AnyObject {
    var name: String { get }
    func setup(in directory: URL) throws
    /// Write `data` once. `flushMode` controls whether the call blocks until the write is durable.
    func write(_ data: Data, flushMode: FlushMode) throws
    func teardown() throws
}

enum StorageError: Error {
    case notSetUp
    case writeFailed
}
