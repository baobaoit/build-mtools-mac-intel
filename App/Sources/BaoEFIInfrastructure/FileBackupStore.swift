import BaoEFIApplication
import BaoEFIDomain
import Foundation

public struct FileBackupStore: BackupStore {
    private static let infoName = "info.json"
    private let folders: AppFolders
    /// Returns once a file or folder has reached its disk.
    private let flush: @Sendable (URL) throws -> Void

    public init(folders: AppFolders) {
        self.init(folders: folders, flush: Disk.flush)
    }

    init(folders: AppFolders, flush: @escaping @Sendable (URL) throws -> Void) {
        self.folders = folders
        self.flush = flush
    }

    // MARK: Backups

    public func backups() async throws -> [Backup] {
        guard FileManager.default.fileExists(atPath: folders.backups.path) else { return [] }
        return try FileManager.default.contentsOfDirectory(atPath: folders.backups.path).sorted().compactMap(backup)
    }

    /// The image is what counts: a backup whose information is lost can still be restored.
    private func backup(id: String) -> Backup? {
        let folder = folders.backup(id)
        if let info = try? decode(BackupInfo.self, from: folder.appending(path: Self.infoName)) { return info.backup(id: id) }
        let image = folder.appending(path: AppFolders.originalName)
        guard let record = PartitionRecord(in: folder), let attributes = try? FileManager.default.attributesOfItem(atPath: image.path) else { return nil }
        let date = attributes[.modificationDate] as? Date ?? .distantPast
        return Backup(id: id, partition: record.id, size: record.size, digest: record.digest, createdAt: Timestamp(secondsSince1970: Int(date.timeIntervalSince1970)), isKnownGood: false)
    }

    public func save(_ backup: Backup) async throws {
        let draft = folders.draft(backup.id)
        guard FileManager.default.fileExists(atPath: draft.path) else {
            return try encode(BackupInfo(backup), to: folders.backup(backup.id).appending(path: Self.infoName))
        }
        // The EFI may be overwritten next, so from here on a power failure must not cost the backup.
        for name in [AppFolders.originalName, PartitionRecord.fileName] { try flush(draft.appending(path: name)) }
        try encode(BackupInfo(backup), to: draft.appending(path: Self.infoName))
        // efi-safe also makes a copy to edit; the app makes its own when it needs one.
        try? FileManager.default.removeItem(at: draft.appending(path: AppFolders.workName))
        try FileManager.default.createDirectory(at: folders.backups, withIntermediateDirectories: true)
        try flush(draft)
        try FileManager.default.moveItem(at: draft, to: folders.backup(backup.id))
        try flush(folders.backups)
    }

    public func delete(_ backup: Backup) async throws {
        try FileManager.default.removeItem(at: folders.backup(backup.id))
    }

    public func digest(of backup: Backup) async -> FileDigest? {
        await BaoEFIInfrastructure.digest(ofFile: folders.image(.original(backup)))
    }

    /// The new folder also works with `efi-safe restore`, without this app.
    public func export(_ backup: Backup, to folder: FolderPath) async throws -> FileDigest {
        let target = unusedName("BaoEFI \(backup.id)", in: URL(filePath: folder.path))
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: false)
        do {
            for name in [AppFolders.originalName, Self.infoName, PartitionRecord.fileName] {
                let file = folders.backup(backup.id).appending(path: name)
                guard name == AppFolders.originalName || FileManager.default.fileExists(atPath: file.path) else { continue }
                try FileManager.default.copyItem(at: file, to: target.appending(path: name))
                try flush(target.appending(path: name))
            }
            // Not every file system can do this with a folder.
            try? flush(target)
            let image = target.appending(path: AppFolders.originalName)
            Disk.forgetCached(image)
            guard let digest = await BaoEFIInfrastructure.digest(ofFile: image) else { throw CocoaError(.fileReadUnknown) }
            return digest
        } catch {
            try? FileManager.default.removeItem(at: target)
            throw error
        }
    }

    private func unusedName(_ name: String, in folder: URL) -> URL {
        var url = folder.appending(path: name), number = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = folder.appending(path: "\(name) (\(number))")
            number += 1
        }
        return url
    }

    public func freeSpace() async -> Int? {
        var place = folders.root
        while !FileManager.default.fileExists(atPath: place.path), place.path != "/" { place.deleteLastPathComponent() }
        return try? FileManager.default.attributesOfFileSystem(forPath: place.path)[.systemFreeSize] as? Int
    }

    // MARK: Drafts

    public func newDraft() async throws -> BackupDraft {
        try createRoot()
        try FileManager.default.createDirectory(at: folders.drafts, withIntermediateDirectories: true)
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd HH.mm.ss"
        return BackupDraft(id: "\(format.string(from: Date())) \(UUID().uuidString.prefix(4))")
    }

    public func discard(_ draft: BackupDraft) async {
        try? FileManager.default.removeItem(at: folders.draft(draft.id))
    }

    public func removeForgottenDrafts() async {
        try? FileManager.default.removeItem(at: folders.drafts)
    }

    // MARK: Pending write

    public func pendingWrite() async throws -> PendingWrite? {
        guard FileManager.default.fileExists(atPath: folders.pendingWrite.path) else { return nil }
        do { return try decode(PendingWriteInfo.self, from: folders.pendingWrite).write() } catch { throw UnreadableRecord() }
    }

    public func newestWrite() async -> PendingWrite? {
        let logs = ((try? await backups()) ?? []).flatMap { backup in
            // A log is put away when its damage is recorded, or when the next write begins.
            [(folders.history(of: backup), nil), (folders.log(of: backup), PendingWrite(backup: backup, kind: .edit))]
        }
        let newest = logs.compactMap { log, write in dateOfWriteLog(log).map { (date: $0, write: write) } }.max { $0.date < $1.date }
        return newest?.write
    }

    private func dateOfWriteLog(_ log: URL) -> Date? {
        guard text(of: log).isWriteLog, let attributes = try? FileManager.default.attributesOfItem(atPath: log.path) else { return nil }
        return attributes[.modificationDate] as? Date ?? .distantPast
    }

    /// Each write starts with an empty log, so that an old result is never taken for the new one.
    public func setPendingWrite(_ write: PendingWrite?) async throws {
        guard let write else {
            if FileManager.default.fileExists(atPath: folders.pendingWrite.path) { try FileManager.default.removeItem(at: folders.pendingWrite) }
            return
        }
        try createRoot()
        // Damage is recorded before its log is put away, so that quitting in between cannot lose both.
        if write.damage == nil { try putLogAway(of: write.backup) }
        try encode(PendingWriteInfo(write), to: folders.pendingWrite)
        if write.damage != nil { try putLogAway(of: write.backup) }
    }

    private func putLogAway(of backup: Backup) throws {
        let log = folders.log(of: backup), history = folders.history(of: backup)
        guard FileManager.default.fileExists(atPath: log.path) else { return }
        var text = (try? Data(contentsOf: history)) ?? Data()
        text.append(try Data(contentsOf: log))
        try text.write(to: history, options: .atomic)
        try FileManager.default.removeItem(at: log)
    }

    // MARK: Files

    /// EFI copies can contain serial numbers, so only the owner may read them.
    private func createRoot() throws {
        try FileManager.default.createDirectory(at: folders.root, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folders.root.path)
    }

    private func decode<Value: Decodable>(_ type: Value.Type, from file: URL) throws -> Value {
        try JSONDecoder().decode(type, from: Data(contentsOf: file))
    }

    /// Replaces the file in one step, after its contents have reached the disk.
    private func encode(_ value: some Encodable, to file: URL) throws {
        let new = file.appendingPathExtension("new")
        try JSONEncoder().encode(value).write(to: new)
        try flush(new)
        guard rename(new.path, file.path) == 0 else { throw CocoaError(.fileWriteUnknown) }
    }
}
