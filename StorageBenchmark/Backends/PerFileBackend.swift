import Foundation

/// Writes each event to its own uniquely-named file.
/// Aggressive flush: uses a manual open/write/F_FULLFSYNC/close sequence so the fsync covers
/// the exact fd used for the write. Also fsyncs the parent directory to make the new dirent durable.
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
        let path = directory.appendingPathComponent("\(index).bin").path
        index += 1

        let fd = open(path, O_WRONLY | O_CREAT | O_TRUNC, 0o644)
        guard fd >= 0 else { throw StorageError.writeFailed }
        defer { close(fd) }

        let written = data.withUnsafeBytes { ptr in
            Darwin.write(fd, ptr.baseAddress!, data.count)
        }
        guard written == data.count else { throw StorageError.writeFailed }

        if flushMode == .aggressive {
            _ = fcntl(fd, F_FULLFSYNC)
            // Fsync the parent directory to make the new directory entry durable.
            let dirFd = open(directory.path, O_RDONLY)
            if dirFd >= 0 {
                _ = fcntl(dirFd, F_FULLFSYNC)
                close(dirFd)
            }
        }
    }

    func teardown() throws {
        index = 0
    }
}
