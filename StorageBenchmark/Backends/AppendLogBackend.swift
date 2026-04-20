import Foundation

/// Appends every write to a single flat file.
/// Aggressive flush: calls F_FULLFSYNC after each write to flush APFS/SSD write cache.
final class AppendLogBackend: StorageBackend {
    let name = "append_log"

    private var fileHandle: FileHandle?
    private var fd: Int32 = -1

    func setup(in directory: URL) throws {
        let url = directory.appendingPathComponent("appendlog.bin")
        FileManager.default.createFile(atPath: url.path, contents: nil)
        let fh = try FileHandle(forWritingTo: url)
        fileHandle = fh
        fd = fh.fileDescriptor
    }

    func write(_ data: Data, flushMode: FlushMode) throws {
        guard let fh = fileHandle else { throw StorageError.notSetUp }
        try fh.write(contentsOf: data)
        if flushMode == .aggressive {
            // F_FULLFSYNC (51) flushes the drive write cache — stronger than fsync on APFS.
            _ = fcntl(fd, F_FULLFSYNC)
        }
    }

    func teardown() throws {
        try fileHandle?.close()
        fileHandle = nil
        fd = -1
    }
}
