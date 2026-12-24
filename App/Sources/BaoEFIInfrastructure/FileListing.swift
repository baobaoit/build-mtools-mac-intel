import BaoEFIDomain
import Foundation

/// The visible files and folders inside a folder, by relative path in their original spelling.
struct FileListing {
    /// Something that a FAT file system cannot hold, such as a link.
    struct UnsupportedFile: Error {
        let path: String
    }

    private(set) var files: [String] = []
    private(set) var folders: [String] = []
    let root: URL

    /// - Parameter include: which entries of the top level to list.
    init(of root: URL, includingHidden: Bool = false, where include: (String) -> Bool = { _ in true }) throws {
        self.root = root
        try add("", includingHidden: includingHidden, where: include)
    }

    /// Unlike the enumerators of FileManager, this never skips a folder that it cannot read.
    private mutating func add(_ folder: String, includingHidden: Bool, where include: (String) -> Bool) throws {
        let place = folder.isEmpty ? root : root.appending(path: folder)
        for name in try FileManager.default.contentsOfDirectory(atPath: place.path).sorted() {
            guard includingHidden || !name.hasPrefix("."), include(name) else { continue }
            let path = folder.isEmpty ? name : "\(folder)/\(name)"
            switch try FileManager.default.attributesOfItem(atPath: root.appending(path: path).path)[.type] as? FileAttributeType {
            case .typeRegular?: files.append(path)
            case .typeDirectory?:
                folders.append(path)
                try add(path, includingHidden: includingHidden) { _ in true }
            default: throw UnsupportedFile(path: path)
            }
        }
    }

    func url(of path: String) -> URL { root.appending(path: path) }

    func digests() async throws -> [(path: String, digest: FileDigest)] {
        var digests: [(String, FileDigest)] = []
        var rest = files[...]
        while !rest.isEmpty {
            // In parts, because a command line has a limited length.
            let part = rest.prefix(500)
            rest = rest.dropFirst(500)
            let result = try await Command("/usr/bin/shasum", ["-a", "256"] + part.map { url(of: $0).path }).run()
            let lines = result.output.split(separator: "\n")
            guard result.exitCode == 0, lines.count == part.count else { throw ToolFailure(tool: "shasum", result: result) }
            for (path, line) in zip(part, lines) { digests.append((path, FileDigest(shasumLine: line))) }
        }
        return digests
    }

    func tree() async throws -> FileTree {
        try FileTree(files: await digests().map { (EFIPath($0.path), $0.digest) }, folders: folders.map(EFIPath.init))
    }
}

extension FileListing {
    /// The versions of the outermost kexts, for display only.
    func kextVersions() -> [EFIPath: String] {
        var versions: [EFIPath: String] = [:]
        for path in files {
            guard let kext = EFIPath(path).outermostKext, EFIPath(path) == kext / EFIPath("Contents/Info.plist"), let data = try? Data(contentsOf: url(of: path)),
                  let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else { continue }
            versions[kext] = info["CFBundleShortVersionString"] as? String ?? info["CFBundleVersion"] as? String
        }
        return versions
    }
}

extension FileDigest {
    /// shasum marks unusual file names with a backslash in front of the digest.
    fileprivate init(shasumLine line: Substring) {
        self.init(String(line.drop { $0 == "\\" }.prefix(64)))
    }
}

/// The SHA-256 of a file, nil if it cannot be read.
func digest(ofFile file: URL) async -> FileDigest? {
    guard let result = try? await Command("/usr/bin/shasum", ["-a", "256", file.path]).run(), result.exitCode == 0 else { return nil }
    return FileDigest(shasumLine: result.output[...])
}
