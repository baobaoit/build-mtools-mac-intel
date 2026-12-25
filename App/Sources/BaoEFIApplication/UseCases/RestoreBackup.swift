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
        case openCore(RestoredTarget)
        /// The whole partition, because an earlier write may have damaged it. It is not backed up first:
        /// its contents are not worth it, and reading them may fail.
        case repair
        /// After `WholePartitionDamaged`, if the person agrees.
        case wholePartition(current: Backup)
    }

    /// The whole partition is exactly as in the backup, so OpenCore may write log files to a drive that should have none.
    public struct UnsuitedTarget: Hashable, Sendable {
        /// Nil if it cannot be read for certain.
        public let value: Int?
        /// Whether restoring `EFI/OC` of the same backup would set it.
        public let canBeSet: Bool

        public init(value: Int?, canBeSet: Bool) {
            self.value = value
            self.canBeSet = canBeSet
        }
    }

    private let partitions: any PartitionSource
    private let device: any EFIDevice
    private let backups: any BackupStore
    private let images: any ImageStore
    private let configs: any ConfigEditor
    private let makeBackup: MakeBackup

    public init(
        partitions: any PartitionSource, device: any EFIDevice, backups: any BackupStore, images: any ImageStore, configs: any ConfigEditor, time: any TimeSource
    ) {
        self.partitions = partitions
        self.device = device
        self.backups = backups
        self.images = images
        self.configs = configs
        makeBackup = MakeBackup(device: device, backups: backups, time: time)
    }

    /// Finds out whether a backup can be restored right now, and what that means, without writing anything.
    public func check(_ backup: Backup) async throws -> Scope {
        let partition = try await checkedTarget(of: backup)
        if try await isDamaged(backup.partition) { return .repair }
        _ = try await openCore(in: backup)
        return .openCore(try await config(of: backup, for: partition).target)
    }

    /// After the whole partition was restored. Nil if there is nothing to say about its `Target`.
    public func unsuitedTarget(after backup: Backup) async -> UnsuitedTarget? {
        guard let partition = try? PartitionList(try await partitions.partitions()).usablePartition(backup.partition) else { return nil }
        let kind = DriveKind(partition.connection), config: ConfigFile?
        do { config = try await images.configFile(in: .original(backup)) } catch { return kind == .ssd ? UnsuitedTarget(value: nil, canBeSet: false) : nil }
        guard let config else { return nil }
        let values = await configs.values(in: config)
        guard RestoredTarget(kind, inBackup: values) != .asInBackup else { return nil }
        // Restoring EFI/OC starts from the partition as it is now, so it stops if the file system came back damaged.
        let canBeSet = if await adapted(config, to: kind).file == nil { false } else { await hasGoodFileSystem(backup) }
        return UnsuitedTarget(value: values.target, canBeSet: canBeSet)
    }

    private func hasGoodFileSystem(_ backup: Backup) async -> Bool {
        do { return try await images.fileSystemError(in: .original(backup)) == nil } catch { return false }
    }

    public func callAsFunction(_ backup: Backup, _ scope: Scope = .openCore(.asInBackup), onStage: @escaping StageHandler = { _ in }) async throws -> FinishedWrite {
        let isDamaged = try await isDamaged(backup.partition)
        let partition = try await checkedTarget(of: backup)
        if case .wholePartition(let current) = scope, current.partition != backup.partition { throw Backup.Unusable.otherPartition }

        switch (scope, isDamaged) {
        case (.openCore(let target), false):
            return try await restoreOpenCore(of: backup, target, to: partition, onStage: onStage)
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

    /// What `Target` will be on the partition, and the config.plist to write instead of the one in the backup.
    /// Throws if it cannot be read: then nobody knows what would be written.
    private func config(of backup: Backup, for partition: EFIPartition) async throws -> (target: RestoredTarget, file: ConfigFile?) {
        guard let config = try await images.configFile(in: .original(backup)) else { return (.asInBackup, nil) }
        return await adapted(config, to: DriveKind(partition.connection))
    }

    private func adapted(_ config: ConfigFile, to kind: DriveKind) async -> (target: RestoredTarget, file: ConfigFile?) {
        let target = RestoredTarget(kind, inBackup: await configs.values(in: config))
        guard let value = target.newTarget else { return (target, nil) }
        guard let new = try? await configs.replacing([.target: .number(value)], in: config), await configs.values(in: new).target == value,
              await configs.isSame(new, as: config) else { return (.cannotChange, nil) }
        return (target, new)
    }

    private func restoreOpenCore(
        of backup: Backup, _ agreed: RestoredTarget, to partition: EFIPartition, onStage: @escaping StageHandler
    ) async throws -> FinishedWrite {
        let config = try await config(of: backup, for: partition)
        // The backup has not changed, so it must be the connection.
        guard config.target == agreed else { throw WriteRefusal.connectedDifferently }
        var wanted = try await openCore(in: backup)
        if let file = config.file { wanted = wanted.replacing(EFIPath("config.plist"), with: file.digest) }
        let current = try await makeBackup(of: partition, onStage: onStage)
        let restore = try OpenCoreRestore(of: wanted, over: try await readableFiles(in: current), current: current)

        let image = Image.workingCopy(current)
        do {
            try await images.makeWorkingCopy(of: current)
            try await images.replaceOpenCore(inWorkingCopyOf: current, with: backup, config: config.file)
            guard let digest = await images.digest(of: image) else { throw ApplyFailure.other("The edited copy cannot be read.") }
            let request = try restore.writeRequest(to: partition, image: digest, contents: try await images.contents(of: image))
            let result = try await writing(current, .restoreOpenCore, setsTarget: config.file != nil) { await device.write(request, onStage: onStage) }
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

    private func writing(
        _ backup: Backup, _ kind: PendingWrite.Kind, setsTarget: Bool = false, _ write: () async -> WriteOutcome
    ) async throws -> FinishedWrite {
        let journal = WriteJournal(backups: backups)
        let pending = try await journal.begin(backup, kind, setsTarget: setsTarget)
        let outcome = await write()
        // If this fails, the write stays pending and its log is read when the app opens again.
        try? await journal.end(pending, outcome)
        return FinishedWrite(write: pending, outcome: outcome)
    }
}
