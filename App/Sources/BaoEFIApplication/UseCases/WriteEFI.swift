import BaoEFIDomain

/// Writes the checked working copy of a session to its partition.
public struct WriteEFI: Sendable {
    private let partitions: any PartitionSource
    private let device: any EFIDevice
    private let backups: any BackupStore
    private let images: any ImageStore

    public init(partitions: any PartitionSource, device: any EFIDevice, backups: any BackupStore, images: any ImageStore) {
        self.partitions = partitions
        self.device = device
        self.backups = backups
        self.images = images
    }

    public func callAsFunction(_ session: EditSession, onStage: @escaping StageHandler = { _ in }) async throws -> (EditSession, WriteOutcome) {
        guard try await backups.pendingWrite() == nil else { throw UnresolvedWrite() }
        let request = try session.writeRequest(connected: PartitionList(try await partitions.partitions()))
        // The files on this Mac must still be the ones that were copied and checked.
        try request.backup.checkRestore(to: request.partition, currentDigest: await backups.digest(of: request.backup))
        guard await images.digest(of: .workingCopy(request.backup)) == request.image else { throw WriteRefusal.notChecked }

        let journal = WriteJournal(backups: backups)
        let write = try await journal.begin(request.backup, .edit)
        let outcome = await device.write(request, onStage: onStage)
        // If this fails, the write stays pending and its log is read when the app opens again.
        try? await journal.end(write, outcome)

        var session = session
        session.finishWrite(outcome)
        if session.state == .ended || session.state == .needsNewCopy { await images.deleteWorkingCopy(of: request.backup) }
        return (session, outcome)
    }
}
