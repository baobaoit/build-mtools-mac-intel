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
}
