import BaoEFIDomain

/// Backups are only ever deleted here, when the person asks for it.
public struct ManageBackups: Sendable {
    public enum CannotDelete: Error, Hashable {
        case knownGood, neededForRepair
    }

    public struct ExportFailed: Error, Hashable {
        public init() {}
    }

    private let store: any BackupStore

    public init(backups: any BackupStore) {
        store = backups
    }

    public func backups(of partition: PartitionID) async throws -> [Backup] {
        try await store.backups().filter { $0.partition == partition }.sorted { $0.createdAt > $1.createdAt }
    }

    public func totalSize() async throws -> Int {
        try await store.backups().reduce(0) { $0 + $1.size }
    }

    public func freeSpace() async -> Int? {
        await store.freeSpace()
    }

    public func mark(_ backup: Backup, knownGood: Bool) async throws -> Backup {
        var backup = backup
        backup.isKnownGood = knownGood
        try await store.save(backup)
        return backup
    }

    public func delete(_ backup: Backup) async throws {
        guard backup.canBeDeleted else { throw CannotDelete.knownGood }
        guard try await store.pendingWrite()?.backup.id != backup.id else { throw CannotDelete.neededForRepair }
        try await store.delete(backup)
    }

    public func export(_ backup: Backup, to folder: FolderPath) async throws {
        guard try await store.export(backup, to: folder) == backup.digest else { throw ExportFailed() }
    }
}
