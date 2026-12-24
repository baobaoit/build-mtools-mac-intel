import Foundation

/// Getting files past the memory in which macOS keeps them for a while.
enum Disk {
    /// Returns once a file or folder has really reached the disk.
    @Sendable static func flush(_ file: URL) throws {
        let descriptor = open(file.path, O_RDONLY)
        guard descriptor >= 0 else { throw CocoaError(.fileReadUnknown, userInfo: [NSFilePathErrorKey: file.path]) }
        defer { close(descriptor) }
        #if canImport(Darwin)
        // Also empties the memory of the drive itself. Not every file system offers this.
        if fcntl(descriptor, F_FULLFSYNC) == 0 { return }
        #endif
        guard fsync(descriptor) == 0 else { throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: file.path]) }
    }

    /// Makes the next read of a flushed file come from the drive.
    static func forgetCached(_ file: URL) {
        let descriptor = open(file.path, O_RDONLY)
        guard descriptor >= 0 else { return }
        defer { close(descriptor) }
        #if canImport(Darwin)
        let size = Int(lseek(descriptor, 0, SEEK_END))
        guard size > 0, let map = mmap(nil, size, PROT_READ, MAP_SHARED, descriptor, 0), map != MAP_FAILED else { return }
        msync(map, size, MS_INVALIDATE)
        munmap(map, size)
        #else
        posix_fadvise(descriptor, 0, 0, POSIX_FADV_DONTNEED)
        #endif
    }
}
