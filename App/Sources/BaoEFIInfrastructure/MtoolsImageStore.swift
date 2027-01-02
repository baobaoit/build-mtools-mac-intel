import BaoEFIApplication
import BaoEFIDomain
import Foundation

/// Images on this Mac, read and changed with mtools instead of being mounted.
public struct MtoolsImageStore: ImageStore {
    private static let openCoreFolder = "EFI/OC"
    private let tools: Toolbox
    private let folders: AppFolders

    public init(tools: Toolbox, folders: AppFolders) {
        self.tools = tools
        self.folders = folders
    }

    private func mtools(_ image: Image) -> Mtools { Mtools(tools: tools, image: folders.image(image)) }

    // MARK: Reading

    public func contents(of image: Image) async throws -> FileTree {
        let files = try await mtools(image).extractAll()
        guard let openCore = Self.openCoreFolder(in: files.url) else { return try FileTree(files: []) }
        return try await FileListing(of: openCore).tree()
    }

    private static func openCoreFolder(in root: URL) -> URL? { place(of: EFIPath(openCoreFolder), in: root) }

    /// Where it really is, because the letter case may differ.
    private static func place(of path: EFIPath, in root: URL) -> URL? {
        path.components.reduce(root) { folder, name in
            guard let folder, let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return nil }
            return names.first { $0.lowercased() == name.lowercased() }.map { folder.appending(path: $0) }
        }
    }

    public func configFile(in image: Image) async throws -> ConfigFile? {
        let files = try await mtools(image).extractAll()
        guard let openCore = Self.openCoreFolder(in: files.url), let config = try Self.configFile(in: openCore) else { return nil }
        return try await ConfigFile(Data(contentsOf: config))
    }

    private static func configFile(in openCore: URL) throws -> URL? {
        try FileManager.default.contentsOfDirectory(atPath: openCore.path).first { EFIPath($0) == FolderReader.configFile }.map { openCore.appending(path: $0) }
    }

    public func kextVersions(in image: Image) async throws -> [EFIPath: String] {
        let files = try await mtools(image).extractAll()
        guard let openCore = Self.openCoreFolder(in: files.url) else { return [:] }
        return try FileListing(of: openCore).kextVersions()
    }

    public func fileSystemError(in image: Image) async throws -> String? {
        let result = try await tools.command("fsck_msdos", ["-n", folders.image(image).path]).run()
        // 127 means that there is no such tool.
        guard result.exitCode != 127 else { throw ToolFailure(tool: "fsck_msdos", result: result) }
        guard result.exitCode != 0 else { return nil }
        // Lines with ** only say what is being checked.
        let lines = (result.output + "\n" + result.errors).split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        return lines.first { !$0.isEmpty && !$0.hasPrefix("**") && !$0.hasPrefix("fsck") } ?? "error \(result.exitCode)"
    }

    public func damagedFiles(in image: Image) async throws -> [EFIPath] {
        let files = try await mtools(image).extractAll()
        guard let openCore = Self.openCoreFolder(in: files.url) else { return [] }
        let listing = try FileListing(of: openCore)
        return try listing.files.filter { path in
            guard let format = FileFormat(of: EFIPath(path)) else { return false }
            let data = try Data(contentsOf: listing.url(of: path))
            // Empty files are reported separately.
            return !data.isEmpty && format.isDamaged(data)
        }.map(EFIPath.init).sorted()
    }

    public func digest(of image: Image) async -> FileDigest? {
        await BaoEFIInfrastructure.digest(ofFile: folders.image(image))
    }

    // MARK: Working copy

    public func makeWorkingCopy(of backup: Backup) async throws {
        await deleteWorkingCopy(of: backup)
        let copy = folders.image(.workingCopy(backup))
        try FileManager.default.copyItem(at: folders.image(.original(backup)), to: copy)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: copy.path)
        guard await digest(of: .workingCopy(backup)) == backup.digest else { throw Backup.Unusable.fileChanged }
    }

    public func deleteWorkingCopy(of backup: Backup) async {
        try? FileManager.default.removeItem(at: folders.image(.workingCopy(backup)))
    }

    public func apply(_ changes: [ChangePlan.Change], from folder: FolderPath, config: ConfigFile, toWorkingCopyOf backup: Backup) async throws(ApplyFailure) {
        do {
            let image = mtools(.workingCopy(backup))
            // Old files go first: this makes room, and leaves nothing of an old kext inside the new one.
            for change in changes where [.replace, .update, .remove].contains(change.action) {
                try await image.delete("\(Self.openCoreFolder)/\(change.path)")
            }

            try await add(newFiles(changes, from: folder, config: config), to: image)
            try await checkRest(of: backup)
        } catch let failure as ApplyFailure {
            throw failure
        } catch {
            throw .other("\(error)")
        }
    }

    public func replaceOpenCore(inWorkingCopyOf current: Backup, with backup: Backup, config: ConfigFile?) async throws(ApplyFailure) {
        do {
            // The files of the backup are put back as they were, also hidden and empty ones.
            let files = try await mtools(.original(backup)).extractAll(), stage = try TemporaryFolder()
            let target = stage.url.appending(path: Self.openCoreFolder)
            guard let openCore = Self.openCoreFolder(in: files.url) else { throw ApplyFailure.other("There is no EFI/OC in the backup.") }
            try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: openCore, to: target)
            if let config, let file = try Self.configFile(in: target) { try Self.write(config, to: file, datedLike: file) }

            let image = mtools(.workingCopy(current)), before = try await image.extractAll()
            if Self.openCoreFolder(in: before.url) != nil { try await image.delete(Self.openCoreFolder) }
            try await add(stage, to: image)
            try await checkRest(of: current)
        } catch let failure as ApplyFailure {
            throw failure
        } catch {
            throw .other("\(error)")
        }
    }

    /// Adds files in the same layout as on the EFI, if there is room for all of them.
    private func add(_ new: TemporaryFolder, to image: Mtools) async throws {
        let needed = try Self.space(of: new.url, clusterSize: image.clusterSize()), available = try await image.freeBytes()
        guard needed > 0 else { return }
        guard needed <= available else { throw ApplyFailure.full(needed: needed, available: available) }
        do { try await image.add(new.url.appending(path: "EFI")) } catch is Mtools.DiskFull { throw ApplyFailure.full(needed: needed, available: available) }
    }

    /// Collects the files to add on this Mac's disk, in the same layout as on the EFI.
    private func newFiles(_ changes: [ChangePlan.Change], from folder: FolderPath, config: ConfigFile) throws -> TemporaryFolder {
        let paths = changes.filter { $0.action != .remove }.map(\.path)
        let stage = try TemporaryFolder()
        let target = stage.url.appending(path: Self.openCoreFolder)
        guard !paths.isEmpty else { return stage }

        let source = try FileListing(of: URL(filePath: folder.path)) { FolderReader.parts.contains(EFIPath($0)) }
        func isNew(_ path: String) -> Bool { paths.contains { $0 == EFIPath(path) || EFIPath(path).isInside($0) } }
        for path in source.folders where isNew(path) {
            try FileManager.default.createDirectory(at: target.appending(path: path), withIntermediateDirectories: true)
        }
        for path in source.files where isNew(path) {
            let file = target.appending(path: path)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            if EFIPath(path) == FolderReader.configFile {
                try Self.write(config, to: file, datedLike: source.url(of: path))
            } else {
                try FileManager.default.copyItem(at: source.url(of: path), to: file)
            }
        }
        // One by one, because anything else in Resources may be a link or unreadable.
        for path in paths where path == UpgradeFiles.openCoreFile || path.isInside(UpgradeFiles.resources) {
            guard let original = Self.place(of: path, in: source.root),
                  try FileManager.default.attributesOfItem(atPath: original.path)[.type] as? FileAttributeType == .typeRegular else { continue }
            let file = target.appending(path: "\(path)")
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: original, to: file)
        }
        return stage
    }

    private static func write(_ config: ConfigFile, to file: URL, datedLike original: URL) throws {
        let date = try FileManager.default.attributesOfItem(atPath: original.path)[.modificationDate]
        try Data(config.bytes).write(to: file, options: .atomic)
        if let date { try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: file.path) }
    }

    /// The space that files and folders take on FAT, rounded up to whole clusters.
    private static func space(of root: URL, clusterSize: Int) throws -> Int {
        let listing = try FileListing(of: root, includingHidden: true)
        func rounded(_ size: Int) -> Int { (size + clusterSize - 1) / clusterSize * clusterSize }

        let files = try listing.files.reduce(0) { total, path in
            let size = try FileManager.default.attributesOfItem(atPath: listing.url(of: path).path)[.size] as? Int
            return total + rounded(size ?? 0)
        }
        // Each entry takes 32 bytes, and 32 more for every 13 letters of its name.
        let entries = Dictionary(grouping: listing.files + listing.folders) { $0.split(separator: "/").dropLast().joined(separator: "/") }
        let folders = listing.folders.reduce(0) { total, folder in
            let names = (entries[folder] ?? []).map { ($0 as NSString).lastPathComponent }
            return total + rounded(64 + names.reduce(0) { $0 + 32 + ($1.utf16.count + 12) / 13 * 32 })
        }
        return files + folders
    }

    /// Only files in EFI/OC may have changed. What happened there is compared with the plan by the use case.
    private func checkRest(of backup: Backup) async throws {
        async let before = rest(of: .original(backup))
        async let after = rest(of: .workingCopy(backup))
        let (old, new) = try await (before, after)
        if let path = Set(old.keys).union(new.keys).filter({ old[$0] != new[$0] }).min() { throw ApplyFailure.other("\(path) was changed by mistake.") }
    }

    private func rest(of image: Image) async throws -> [String: FileDigest] {
        let files = try await mtools(image).extractAll()
        if let openCore = Self.openCoreFolder(in: files.url) { try FileManager.default.removeItem(at: openCore) }
        let digests = try await FileListing(of: files.url, includingHidden: true).digests()
        return Dictionary(uniqueKeysWithValues: digests.map { ($0.path, $0.digest) })
    }
}
