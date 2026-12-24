import BaoEFIDomain

/// Gives up on repairing a drive that is gone, such as a broken USB drive. Until then,
/// its damage blocks writing to every other drive.
public struct ForgetDamage: Sendable {
    public struct StillConnected: Error, Hashable {
        public init() {}
    }

    private let partitions: any PartitionSource
    private let backups: any BackupStore

    public init(partitions: any PartitionSource, backups: any BackupStore) {
        self.partitions = partitions
        self.backups = backups
    }

    public func callAsFunction() async throws {
        guard let write = try await backups.pendingWrite() else { return }
        guard write.damage != nil else { throw UnresolvedWrite() }
        guard try await !partitions.partitions().contains(where: { $0.id == write.backup.partition }) else { throw StillConnected() }
        try await backups.setPendingWrite(nil)
    }

    /// When nobody but the person can tell how the last write ended.
    public func ignoreUnreadableRecord() async throws {
        do {
            _ = try await backups.pendingWrite()
        } catch is UnreadableRecord {
            try await backups.setPendingWrite(nil)
        }
    }
}
