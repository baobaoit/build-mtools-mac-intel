import BaoEFIDomain

public typealias StageHandler = @Sendable (Stage) -> Void

/// What a copy or a write is doing right now.
public enum Stage: Hashable, Sendable {
    case waitingForPassword, checking, reading, writing, verifying, restoring
}

public enum CopyFailure: Error, Hashable {
    /// The person closed the password dialog.
    case cancelled
    case notEnoughDiskSpace
    /// Two reads gave different results.
    case unstableReads
    case other(String)
}

public enum ApplyFailure: Error, Hashable {
    case full(needed: Int, available: Int)
    case other(String)
}

public enum DownloadFailure: Error, Hashable {
    case offline
    /// Stopped because it took too long, twice.
    case tooSlow
    /// The downloaded ocvalidate reports another version than the one asked for.
    case wrongVersion
    case other(String)
}

public struct UnreadableFolder: Error, Hashable {
    public enum Reason: Hashable, Sendable {
        case noConfigPlist
        case problem(Problem)
    }

    public let reason: Reason

    public init(_ reason: Reason) {
        self.reason = reason
    }
}

public struct FolderPath: Hashable, Sendable {
    public let path: String

    public init(_ path: String) {
        self.path = path
    }
}

public enum Image: Hashable, Sendable {
    case original(Backup)
    case workingCopy(Backup)
}

/// A backup that is still being made.
public struct BackupDraft: Hashable, Sendable {
    public let id: String

    public init(id: String) {
        self.id = id
    }
}

/// The folder with the person's own config.plist, kexts, ACPI files and drivers.
public struct PreparedFolder: Hashable, Sendable {
    public let files: FileTree
    public let config: ConfigDeclarations
    /// See `ImageStore.kextVersions(in:)`.
    public let kextVersions: [EFIPath: String]

    public init(files: FileTree, config: ConfigDeclarations, kextVersions: [EFIPath: String] = [:]) {
        self.files = files
        self.config = config
        self.kextVersions = kextVersions
    }
}

/// Remembered before a write starts, so that its result can be shown even if the app quits.
public struct PendingWrite: Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        case edit, restoreOpenCore
        /// Of the whole partition.
        case restore
    }

    public let backup: Backup
    public let kind: Kind
    /// How the partition was damaged, by this write or by an earlier one that is not repaired yet.
    public let damage: WriteOutcome?

    public init(backup: Backup, kind: Kind, damage: WriteOutcome? = nil) {
        self.backup = backup
        self.kind = kind
        self.damage = damage
    }
}

/// How a write to a partition ended.
public struct FinishedWrite: Hashable, Sendable {
    public let write: PendingWrite
    public let outcome: WriteOutcome

    public init(write: PendingWrite, outcome: WriteOutcome) {
        self.write = write
        // For efi-safe, an image with another EFI/OC is an edited one.
        self.outcome = write.kind == .restoreOpenCore && outcome == .written ? .restored : outcome
    }
}

/// There is a record of a write, but it cannot be read. The write may have damaged a partition.
public struct UnreadableRecord: Error, Hashable {
    public init() {}
}

public enum WriteStatus: Hashable, Sendable {
    /// Or cut off before anything was written.
    case notStarted
    case running(Stage)
    case finished(WriteOutcome)
    /// It had begun to write, did not finish and is no longer running.
    case cutOff
}
