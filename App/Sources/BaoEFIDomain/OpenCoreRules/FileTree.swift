/// The files of an `EFI/OC` folder, or of a prepared folder with the same layout. Hidden files are left out.
public struct FileTree: Hashable, Sendable {
    /// Two names that differ only in letter case cannot both exist on the EFI partition.
    public struct NameClash: Error, Hashable {
        public let path: EFIPath

        public init(_ path: EFIPath) {
            self.path = path
        }
    }

    private let files: [EFIPath: FileDigest]
    private let folders: Set<EFIPath>

    public init(files: [(EFIPath, FileDigest)], folders: [EFIPath] = []) throws(NameClash) {
        var visible: [EFIPath: FileDigest] = [:]
        for (path, digest) in files where !path.isHidden {
            guard visible.updateValue(digest, forKey: path) == nil else { throw NameClash(path) }
        }
        self.files = visible
        self.folders = Set(folders.filter { !$0.isHidden })
    }

    /// The same files, except that an existing one has other contents.
    public func replacing(_ path: EFIPath, with digest: FileDigest) -> FileTree {
        FileTree(files: files[path] == nil ? files : files.merging([path: digest]) { $1 }, folders: folders)
    }

    /// The same files and these. One that is in both has the new contents.
    public func adding(_ more: [EFIPath: FileDigest]) -> FileTree {
        FileTree(files: files.merging(more) { $1 }, folders: folders)
    }

    private init(files: [EFIPath: FileDigest], folders: Set<EFIPath>) {
        self.files = files
        self.folders = folders
    }

    public var paths: Set<EFIPath> { Set(files.keys) }

    public subscript(path: EFIPath) -> FileDigest? { files[path] }

    /// The files inside a folder, by path relative to it. Nil if there is no such folder.
    public func contents(of folder: EFIPath) -> [EFIPath: FileDigest]? {
        var contents: [EFIPath: FileDigest] = [:]
        for (path, digest) in files {
            if let relative = path.relative(to: folder) { contents[relative] = digest }
        }
        let exists = !contents.isEmpty || folders.contains { $0 == folder || $0.isInside(folder) }
        return exists ? contents : nil
    }

    /// Every kext, including those inside other kexts.
    public var allKexts: Set<EFIPath> {
        Set(files.keys.flatMap { $0.kexts.filter($0.isInside) } + folders.flatMap(\.kexts))
    }

    /// The outermost kexts inside a folder, relative to it.
    public func kexts(in folder: EFIPath) -> Set<EFIPath> {
        let inside = files.keys.compactMap { $0.relative(to: folder) }.filter { $0 != $0.outermostKext }
            + folders.compactMap { $0.relative(to: folder) }
        return Set(inside.compactMap(\.outermostKext))
    }
}
