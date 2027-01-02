import BaoEFIApplication
import BaoEFIDomain

extension AppModel {
    /// What the main part of the window shows. Each case carries exactly what it needs,
    /// so there is no way to be at a step without its results.
    public enum Screen: Hashable, Sendable {
        /// Finding out whether a write was still running when the app quit.
        case starting
        /// Nobody but the person can tell how the last write ended.
        case unsettled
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
            /// The folder is read again only if there is a new release.
            case lookingForReleases
            case failed(String)
            case read(PreparedEdit)
        }

        public internal(set) var session: EditSession
        public let openCore: OpenCoreBuild
        /// Problems that were already on the EFI when it was copied.
        public let warnings: [Problem]
        public internal(set) var folder: FolderPath?
        public internal(set) var reading = Reading.noFolder
        /// Settings of the drive that should not come from the usual place. Another folder, or reading it again, starts over.
        var choices = DriveChoices()
        /// Stays when the folder is read again, as long as it has the same OpenCore.efi.
        var openCoreChoice = OpenCoreChoice.keep

        public var edit: PreparedEdit? { if case .read(let edit) = reading { edit } else { nil } }
        public var failure: String? { if case .failed(let message) = reading { message } else { nil } }
        public var isReading: Bool { reading == .reading || reading == .lookingForReleases }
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
            case restoreOpenCore
            /// Of the whole partition, after it was backed up.
            case restore
            /// Of the whole partition, which is not backed up because an earlier write has damaged it.
            case repair
        }

        public enum Phase: Hashable, Sendable {
            /// Nothing has been written. A restore of EFI/OC is backing up the current EFI.
            case before
            case writing, verifying
            /// The write failed and the original is being put back.
            case restoring
        }

        public let backup: Backup
        public let kind: Kind
        /// `EFI/OC` of the backup, but with another `Target`.
        public let setsTarget: Bool
        public private(set) var phase = Phase.before
        public private(set) var isWaitingForPassword = false

        init(backup: Backup, kind: Kind, setsTarget: Bool = false) {
            self.backup = backup
            self.kind = kind
            self.setsTarget = setsTarget
        }

        mutating func advance(to stage: Stage) {
            isWaitingForPassword = stage == .waitingForPassword
            switch stage {
            case .writing: phase = .writing
            case .restoring: phase = .restoring
            // The copy before a restore is verified too.
            case .verifying where phase == .writing: phase = .verifying
            case .waitingForPassword, .checking, .reading, .verifying: break
            }
        }
    }

    public struct Finished: Hashable, Sendable {
        public let writing: Writing
        public let outcome: WriteOutcome
        /// The write ended while the app was closed, or was cut off with it.
        public let wasResumed: Bool
        let editing: Editing?
        /// After the whole partition was restored, if OpenCore may write log files to this drive now.
        var unsuitedTarget: RestoreBackup.UnsuitedTarget?

        public var note: Note? { unsuitedTarget.map(Note.init) }
        public var canSetTarget: Bool { unsuitedTarget?.canBeSet == true }
        public var partition: PartitionID { writing.backup.partition }
        public var canGoBackToEdit: Bool { editing?.session.state == .open }
    }

    public struct RestoreQuestion: Hashable, Sendable {
        public enum Scope: Hashable, Sendable {
            case openCore
            /// Found out while restoring EFI/OC, which has backed up the current EFI but written nothing.
            case wholePartition(RestoreBackup.WholePartitionDamaged)
            /// An earlier write may have damaged the EFI, so it is not backed up first.
            case repair
        }

        public let backup: Backup
        public internal(set) var scope: Scope
        /// For `openCore`: what the drive will have.
        public internal(set) var target = RestoredTarget.asInBackup
        /// Nil while the backup is being checked.
        public internal(set) var openCore: OpenCoreIdentification?
        /// Why the backup cannot be restored.
        public internal(set) var problem: String?

        public var isChecking: Bool { openCore == nil && problem == nil }
        public var canRestore: Bool { !isChecking && problem == nil }
        public var note: Note? { scope == .openCore && canRestore && target == .cannotChange ? .targetCannotChange : nil }
    }
}

extension AppModel.Writing {
    init(_ write: PendingWrite) {
        let kind: Kind = switch write.kind { case .edit: .edit; case .restoreOpenCore: .restoreOpenCore; case .restore: .restore }
        self.init(backup: write.backup, kind: kind, setsTarget: write.setsTarget)
    }
}
