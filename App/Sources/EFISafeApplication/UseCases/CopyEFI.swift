import EFISafeDomain

public struct CopiedEFI: Hashable, Sendable {
    public let session: EditSession
    /// Problems that were already on the EFI.
    public let warnings: [Problem]
}

/// Copies an EFI partition to this Mac as a backup and starts an edit session.
public struct CopyEFI: Sendable {
    private let partitions: any PartitionSource
    private let makeBackup: MakeBackup
    private let images: any ImageStore

    public init(partitions: any PartitionSource, device: any EFIDevice, backups: any BackupStore, images: any ImageStore, time: any TimeSource) {
        self.partitions = partitions
        self.images = images
        makeBackup = MakeBackup(device: device, backups: backups, time: time)
    }

    public func callAsFunction(_ id: PartitionID, onStage: @escaping StageHandler = { _ in }) async throws -> CopiedEFI {
        let partition = try PartitionList(try await partitions.partitions()).usablePartition(id)
        let backup = try await makeBackup(of: partition, onStage: onStage)
        return CopiedEFI(session: try EditSession(partition: partition, backup: backup), warnings: await warnings(for: backup))
    }

    /// The copy is an exact backup whatever its files look like, so nothing here is an error.
    private func warnings(for backup: Backup) async -> [Problem] {
        do {
            return try await images.contents(of: .original(backup)).emptyFiles
        } catch {
            return [.fileSystemDamaged(details: "Its files cannot be read.")]
        }
    }
}

struct MakeBackup: Sendable {
    let device: any EFIDevice
    let backups: any BackupStore
    let time: any TimeSource

    /// Either a complete backup is saved, or nothing is left behind.
    func callAsFunction(of partition: EFIPartition, onStage: @escaping StageHandler) async throws -> Backup {
        let draft = try await backups.newDraft()
        do {
            let digest = try await device.copy(partition, to: draft, onStage: onStage)
            let backup = Backup(id: draft.id, partition: partition.id, size: partition.size, digest: digest, createdAt: await time.now(), isKnownGood: false)
            try await backups.save(backup)
            return backup
        } catch {
            await backups.discard(draft)
            throw error
        }
    }
}
