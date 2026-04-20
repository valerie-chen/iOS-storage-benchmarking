import Foundation

/// Writes each event to its own uniquely-named file.
/// Aggressive flush: opens the written file and calls F_FULLFSYNC.
final class PerFileBackend: StorageBackend {
    let name = "per_file"

    private var directory: URL = URL(fileURLWithPath: "/tmp")
    private var index = 0

    func setup(in directory: URL) throws {
        self.directory = directory.appendingPathComponent("per_file", isDirectory: true)
        try FileManager.default.createDirectory(at: self.directory, withIntermediateDirectories: true)
        index = 0
    }

    func write(_ data: Data, flushMode: FlushMode) throws {
        let url = directory.appendingPathComponent("\(index).bin")
        index += 1
        // .atomic uses a tmp file + rename — still not guaranteed durable
        try data.write(to: url, options: [])
        if flushMode == .aggressive {
            let f = open(url.path, O_WRONLY)
            if f >= 0 {
                _ = fcntl(f, F_FULLFSYNC)
                close(f)
            }
        }
    }

    func teardown() throws {
        // Caller deletes the scratch directory; we just reset state.
        index = 0
    }
}
