public enum WriteRefusal: Error, Hashable {
    case notChecked, checksFailed, noChanges
    case notConnected, sharedID
    /// Its config.plist was prepared for the rules of another kind of drive.
    case connectedDifferently
    case sessionEnded, needsNewCopy, needsRestore
}

extension PartitionList {
    /// The partition as it is connected now, unless it cannot be told apart from another one.
    public func usablePartition(_ id: PartitionID) throws(WriteRefusal) -> EFIPartition {
        guard let entry = entries.first(where: { $0.partition.id == id }) else { throw .notConnected }
        guard entry.lock == nil else { throw .sharedID }
        return entry.partition
    }
}

/// Permission to write. Only an `EditSession` and an `OpenCoreRestore` can create one.
public struct WriteRequest: Hashable, Sendable {
    public let partition: EFIPartition
    public let backup: Backup
    /// The digest of the image that passed all checks.
    public let image: FileDigest
    /// `EFI/OC` comes from a backup, so it is written as it was, even with files that are empty.
    public let isRestore: Bool
}

/// One piece of work on one partition, from copying it to writing it back.
public struct EditSession: Hashable, Sendable {
    public enum State: Hashable, Sendable {
        case open, ended, needsNewCopy, needsRestore
    }

    /// One reading of the prepared folder.
    public struct Edit: Hashable, Sendable {
        let number: Int
    }

    private enum Progress: Hashable {
        case notChecked
        case checked(plan: ChangePlan.State, report: CheckReport, image: FileDigest)
    }

    public let partition: PartitionID
    /// How the drive was connected when it was copied decides what its config.plist must say.
    public let kind: DriveKind
    public let backup: Backup
    public private(set) var state = State.open
    private var edit = Edit(number: 0)
    private var progress = Progress.notChecked

    public init(partition: EFIPartition, backup: Backup) throws(Backup.Unusable) {
        guard backup.partition == partition.id else { throw .otherPartition }
        self.partition = partition.id
        kind = DriveKind(partition.connection)
        self.backup = backup
    }

    /// Call this each time the prepared folder is read. Earlier results no longer count.
    public mutating func startEdit() throws(WriteRefusal) -> Edit {
        try requireOpen()
        edit = Edit(number: edit.number + 1)
        progress = .notChecked
        return edit
    }

    /// Results of an edit that has been replaced by a newer one are ignored.
    public mutating func finishEdit(_ edit: Edit, plan: ChangePlan.State, report: CheckReport, image: FileDigest) {
        guard edit == self.edit else { return }
        progress = .checked(plan: plan, report: report, image: image)
    }

    public func writeRequest(connected: PartitionList) throws(WriteRefusal) -> WriteRequest {
        try requireOpen()
        guard case .checked(let plan, let report, let image) = progress else { throw .notChecked }
        guard report.passed, plan != .blocked else { throw .checksFailed }
        guard plan != .noChanges else { throw .noChanges }
        let partition = try connected.usablePartition(partition)
        guard DriveKind(partition.connection) == kind else { throw .connectedDifferently }
        return WriteRequest(partition: partition, backup: backup, image: image, isRestore: false)
    }

    /// Call this after every write, and after this session's backup was restored.
    public mutating func finishWrite(_ outcome: WriteOutcome) {
        guard state != .ended else { return }
        if state == .needsRestore, case .notWritten = outcome { return }   // still damaged
        state = switch outcome {
        case .written: .ended
        case .notWritten(.changed): .needsNewCopy
        case .damaged, .interrupted: .needsRestore
        case .notWritten, .rolledBack, .restored: .open
        }
    }

    private func requireOpen() throws(WriteRefusal) {
        switch state {
        case .open: return
        case .ended: throw .sessionEnded
        case .needsNewCopy: throw .needsNewCopy
        case .needsRestore: throw .needsRestore
        }
    }
}
