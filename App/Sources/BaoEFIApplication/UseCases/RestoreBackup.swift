import BaoEFIDomain

/// Puts a whole EFI partition back to the state of a backup.
public struct RestoreBackup: Sendable {
    private let partitions: any PartitionSource
    private let device: any EFIDevice
    private let backups: any BackupStore
    private let makeBackup: MakeBackup

    public init(partitions: any PartitionSource, device: any EFIDevice, backups: any BackupStore, time: any TimeSource) {
        self.partitions = partitions
        self.device = device
        self.backups = backups
        makeBackup = MakeBackup(device: device, backups: backups, time: time)
    }

    /// Finds out whether a backup can be restored right now, without writing anything.
    public func check(_ backup: Backup) async throws {
        _ = try await checkedTarget(of: backup)
    }

    private func checkedTarget(of backup: Backup) async throws -> EFIPartition {
        let partition = try PartitionList(try await partitions.partitions()).usablePartition(backup.partition)
        try backup.checkRestore(to: partition, currentDigest: await backups.digest(of: backup))
        return partition
    }

    public func callAsFunction(_ backup: Backup, onStage: @escaping StageHandler = { _ in }) async throws -> WriteOutcome {
        let unresolved = try await backups.pendingWrite()
        let isRepair = unresolved?.damage != nil && unresolved?.backup.partition == backup.partition
        guard unresolved == nil || isRepair else { throw UnresolvedWrite() }

        let partition = try await checkedTarget(of: backup)
        // Damaged contents are not worth a backup, and reading them may fail.
        if !isRepair { _ = try await makeBackup(of: partition, onStage: onStage) }

        let journal = WriteJournal(backups: backups)
        let write = try await journal.begin(backup, .restore)
        let outcome = await device.restore(backup, to: partition, onStage: onStage)
        // If this fails, the write stays pending and its log is read when the app opens again.
        try? await journal.end(write, outcome)
        return outcome
    }
}
