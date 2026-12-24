import BaoEFIDomain

/// Puts `EFI/OC` back to the state of a backup. If more than that is damaged, the whole partition.
public struct RestoreBackup: Sendable {
    /// `EFI/OC` cannot be restored on its own. Nothing has been written, only backed up.
    public struct WholePartitionDamaged: Error, Hashable {
        public enum Finding: Hashable, Sendable {
            case fileSystem, unreadableFile
        }

        public let finding: Finding
        /// The damaged state.
        public let current: Backup
    }

    /// What the person agrees to. Nothing beyond it is ever written.
    public enum Scope: Hashable, Sendable {
        case openCore
        /// The whole partition, because an earlier write may have damaged it. It is not backed up first:
        /// its contents are not worth it, and reading them may fail.
        case repair
        /// After `WholePartitionDamaged`, if the person agrees.
        case wholePartition(current: Backup)
    }

    private let partitions: any PartitionSource
    private let device: any EFIDevice
    private let backups: any BackupStore
    private let images: any ImageStore
    private let makeBackup: MakeBackup

    public init(partitions: any PartitionSource, device: any EFIDevice, backups: any BackupStore, images: any ImageStore, time: any TimeSource) {
        self.partitions = partitions
        self.device = device
        self.backups = backups
        self.images = images
        makeBackup = MakeBackup(device: device, backups: backups, time: time)
    }

    /// Finds out whether a backup can be restored right now, and what that means, without writing anything.
    public func check(_ backup: Backup) async throws -> Scope {
        _ = try await checkedTarget(of: backup)
        if try await isDamaged(backup.partition) { return .repair }
        _ = try await openCore(in: backup)
        return .openCore
    }

    public func callAsFunction(_ backup: Backup, _ scope: Scope = .openCore, onStage: @escaping StageHandler = { _ in }) async throws -> FinishedWrite {
        let isDamaged = try await isDamaged(backup.partition)
        let partition = try await checkedTarget(of: backup)
        if case .wholePartition(let current) = scope, current.partition != backup.partition { throw Backup.Unusable.otherPartition }

        switch (scope, isDamaged) {
        case (.openCore, false):
            return try await restoreOpenCore(of: backup, to: partition, onStage: onStage)
        case (.repair, true), (.wholePartition, _):
            return try await writing(backup, .restore) { await device.restore(backup, to: partition, onStage: onStage) }
        case (.openCore, true), (.repair, false):
            throw UnresolvedWrite()
        }
    }

    private func checkedTarget(of backup: Backup) async throws -> EFIPartition {
        let partition = try PartitionList(try await partitions.partitions()).usablePartition(backup.partition)
        try backup.checkRestore(to: partition, currentDigest: await backups.digest(of: backup))
        return partition
    }

    /// If the record of the last write cannot be read, the person has decided that this is the partition to repair.
    private func isDamaged(_ partition: PartitionID) async throws -> Bool {
        do {
            guard let unresolved = try await backups.pendingWrite() else { return false }
            guard unresolved.damage != nil, unresolved.backup.partition == partition else { throw UnresolvedWrite() }
            return true
        } catch is UnreadableRecord {
            return true
        }
    }

    private func openCore(in backup: Backup) async throws -> FileTree {
        let files = try await images.contents(of: .original(backup))
        guard !files.paths.isEmpty else { throw OpenCoreRestore.Refusal.notInBackup }
        return files
    }

    private func restoreOpenCore(of backup: Backup, to partition: EFIPartition, onStage: @escaping StageHandler) async throws -> FinishedWrite {
        let wanted = try await openCore(in: backup)
        let current = try await makeBackup(of: partition, onStage: onStage)
        let restore = try OpenCoreRestore(of: wanted, over: try await readableFiles(in: current), current: current)

        let image = Image.workingCopy(current)
        do {
            try await images.makeWorkingCopy(of: current)
            try await images.replaceOpenCore(inWorkingCopyOf: current, with: backup)
            guard let digest = await images.digest(of: image) else { throw ApplyFailure.other("The edited copy cannot be read.") }
            let request = try restore.writeRequest(to: partition, image: digest, contents: try await images.contents(of: image))
            let result = try await writing(current, .restoreOpenCore) { await device.write(request, onStage: onStage) }
            await images.deleteWorkingCopy(of: current)
            return result
        } catch {
            await images.deleteWorkingCopy(of: current)
            throw error
        }
    }

    private func readableFiles(in current: Backup) async throws -> FileTree {
        guard try await images.fileSystemError(in: .original(current)) == nil else { throw WholePartitionDamaged(finding: .fileSystem, current: current) }
        // The backup to restore could be read just before, so it is this copy that is damaged.
        do { return try await images.contents(of: .original(current)) } catch { throw WholePartitionDamaged(finding: .unreadableFile, current: current) }
    }

    private func writing(_ backup: Backup, _ kind: PendingWrite.Kind, _ write: () async -> WriteOutcome) async throws -> FinishedWrite {
        let journal = WriteJournal(backups: backups)
        let pending = try await journal.begin(backup, kind)
        let outcome = await write()
        // If this fails, the write stays pending and its log is read when the app opens again.
        try? await journal.end(pending, outcome)
        return FinishedWrite(write: pending, outcome: outcome)
    }
}
