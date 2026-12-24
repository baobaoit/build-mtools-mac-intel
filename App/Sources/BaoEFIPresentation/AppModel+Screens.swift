import BaoEFIApplication
import BaoEFIDomain

extension AppModel {
    /// What the main part of the window shows. Each case carries exactly what it needs,
    /// so there is no way to be at a step without its results.
    public enum Screen: Hashable, Sendable {
        /// Finding out whether a write was still running when the app quit.
        case starting
        /// The selected drive, ready to be copied.
        case start
        case copying(Stage)
        case identifying(CopiedEFI)
        case identified(Identified)
        case editing(Editing)
        case reviewing(Review)
        case writing(Writing)
        case finished(Finished)
        case askingToRestore(RestoreQuestion)
    }

    public enum Step: Int, Hashable, Sendable, CaseIterable {
        case copy, edit, review, write
    }

    public struct Identified: Hashable, Sendable {
        public let copied: CopiedEFI
        public let readiness: OpenCoreReadiness

        /// Nil if the version is unknown or its ocvalidate is missing.
        var build: OpenCoreBuild? { if case .ready(let build) = readiness { build } else { nil } }
        public var canContinue: Bool { build != nil }
    }

    public struct Editing: Hashable, Sendable {
        public enum Reading: Hashable, Sendable {
            case noFolder
            case reading
            case failed(String)
            case read(PreparedEdit)
        }

        public internal(set) var session: EditSession
        public let openCore: OpenCoreBuild
        /// Problems that were already on the EFI when it was copied.
        public let warnings: [Problem]
        public internal(set) var folder: FolderPath?
        public internal(set) var reading = Reading.noFolder

        public var edit: PreparedEdit? { if case .read(let edit) = reading { edit } else { nil } }
        public var failure: String? { if case .failed(let message) = reading { message } else { nil } }
        public var isReading: Bool { reading == .reading }
    }

    /// Changes that passed every check. Only `AppModel.review()` makes one.
    public struct Review: Hashable, Sendable {
        public let editing: Editing
        public let edit: PreparedEdit

        init?(_ editing: Editing, connected: PartitionList?) {
            guard let edit = editing.edit, let connected, (try? editing.session.writeRequest(connected: connected)) != nil else { return nil }
            self.editing = editing
            self.edit = edit
        }
    }

    public struct Writing: Hashable, Sendable {
        public enum Kind: Hashable, Sendable {
            case edit
            case restore
            /// A restore of a damaged EFI, which is not backed up first.
            case repair
        }

        public let backup: Backup
        public let kind: Kind
        public internal(set) var stage = Stage.checking
        /// Before this, a restore is still backing up the current EFI.
        public internal(set) var hasStartedWriting = false

        mutating func advance(to stage: Stage) {
            self.stage = stage
            if stage == .writing || stage == .restoring { hasStartedWriting = true }
        }
    }

    public struct Finished: Hashable, Sendable {
        public let writing: Writing
        public let outcome: WriteOutcome
        /// The write ended while the app was closed, or was cut off with it.
        public let wasResumed: Bool
        let editing: Editing?

        public var partition: PartitionID { writing.backup.partition }
        public var canGoBackToEdit: Bool { editing?.session.state == .open }
    }

    public struct RestoreQuestion: Hashable, Sendable {
        public let backup: Backup
        /// Nil while the backup is being checked.
        public internal(set) var openCore: OpenCoreIdentification?
        /// Why the backup cannot be restored.
        public internal(set) var problem: String?

        public var isChecking: Bool { openCore == nil && problem == nil }
        public var canRestore: Bool { !isChecking && problem == nil }
    }
}
