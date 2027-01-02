import BaoEFIApplication
import BaoEFIDomain

/// What the app says. Every message names what happened and what to do about it.
public enum Texts {
    // MARK: Errors
    // The parts are called `text(for:)`: with the same name, `message(for:)` would call itself.

    /// Nil if there is nothing to tell, because the person closed a dialog.
    public static func message(for error: any Error) -> String? {
        switch error {
        case let error as CopyFailure: text(for: error)
        case let error as DownloadFailure: text(for: error)
        case let error as UnreadableFolder: text(for: error)
        case let error as WriteRefusal: text(for: error)
        case let error as Backup.Unusable: text(for: error)
        case let error as OpenCoreRestore.Refusal: text(for: error)
        case let error as ApplyFailure: text(for: error)
        case is UnreadableRecord: "It is not known how the last write ended. Quit the app and open it again to settle that first."
        case is UnresolvedWrite: "An earlier write has not been settled yet. Restore the backup of that drive first."
        case ManageBackups.CannotDelete.knownGood: "Remove the Known Good mark first."
        case ManageBackups.CannotDelete.neededForRepair: "This backup is needed to repair its drive."
        case is ManageBackups.ExportFailed: "The exported copy is not the same as the backup. Try again, or choose another drive."
        case is ForgetDamage.StillConnected: "This drive is connected, so it can be repaired. Restore its backup."
        default: "Something went wrong: \(error)"
        }
    }

    private static func text(for failure: CopyFailure) -> String? {
        switch failure {
        case .cancelled: nil
        case .notEnoughDiskSpace: "There is not enough free space on this Mac."
        case .unstableReads: "The drive gave different data each time it was read. Check the drive and its connection."
        case .other(let details): "The EFI could not be copied: \(details)"
        }
    }

    private static func text(for failure: ApplyFailure) -> String {
        switch failure {
        case .full(let needed, let available):
            let missing = max(1, (needed - available + 1023) / 1024)
            return "There is not enough free space on the EFI partition. \(missing) KB more \(missing == 1 ? "is" : "are") needed."
        case .other(let details): return "The edited copy could not be made: \(details)"
        }
    }

    private static func text(for refusal: OpenCoreRestore.Refusal) -> String {
        switch refusal {
        case .notInBackup: "This backup contains no files in EFI/OC."
        case .alreadyTheSame: "EFI/OC is already the same as in this backup. Nothing was written."
        case .notTheSameFiles: "The copy of EFI/OC is not the same as in the backup, so nothing was written. Try again."
        case .otherPartition: "This backup belongs to another drive."
        }
    }

    public static func text(for failure: DownloadFailure) -> String {
        switch failure {
        case .offline: "There is no internet connection. Connect this Mac to the internet and try again."
        case .tooSlow: "The download took too long and was stopped. Try again, or use a faster connection."
        case .wrongVersion: "The downloaded ocvalidate belongs to another version of OpenCore, so it was not used."
        case .other(let details): "The download failed: \(details)"
        }
    }

    /// Why looking for new releases did not help with the OpenCore.efi in the folder.
    static func text(for outcome: LookForReleases.Outcome) -> String {
        switch outcome {
        case .found(let versions):
            "Found OpenCore \(list(versions)), but OpenCore.efi in your folder is not from \(versions.count == 1 ? "it" : "them"). It may be a custom build or signed."
        case .nothingNew: "There is no new OpenCore release. OpenCore.efi in your folder may be a custom build or signed."
        case .failed(let failure): text(for: failure)
        }
    }

    static func list(_ versions: [OpenCoreVersion]) -> String { versions.map { "\($0)" }.joined(separator: ", ") }

    private static func text(for folder: UnreadableFolder) -> String {
        switch folder.reason {
        case .noConfigPlist: "There is no config.plist in this folder. Choose the folder that contains it."
        case .problem(let problem): "\(problem.title). \(problem.fix)"
        }
    }

    private static func text(for refusal: WriteRefusal) -> String {
        switch refusal {
        case .notChecked: "The edited copy has changed since it was checked. Go back to Edit and choose Reload."
        case .checksFailed: "Some checks did not pass."
        case .noChanges: "There is nothing to write."
        case .notConnected: "The drive is not connected."
        case .connectedDifferently: "This drive is connected in another way than before, so other rules apply to it. Connect it as before, or start again."
        case .sharedID: "Two connected drives have the same ID, so it is not clear which one to use. Disconnect one of them."
        case .sessionEnded, .needsNewCopy: "This copy is out of date. Copy the EFI again."
        case .needsRestore: "The EFI may be damaged. Restore a backup first."
        }
    }

    private static func text(for backup: Backup.Unusable) -> String {
        switch backup {
        case .otherPartition: "This backup belongs to another drive."
        case .partitionResized: "The EFI partition had another size when this backup was made, so it cannot be used."
        case .fileChanged: "This backup file has changed since it was made, so it cannot be used."
        }
    }

    public static func reason(for lock: PartitionList.Lock) -> String {
        switch lock {
        case .sharedID(let devices): "\(devices.joined(separator: " and ")) have the same ID, usually because one drive was cloned. Disconnect one of them."
        }
    }

    // MARK: Names

    public static func name(of build: OpenCoreBuild) -> String {
        "\(build.version) \(name(of: build.type))"
    }

    static func name(of type: OpenCoreBuild.BuildType) -> String { type == .release ? "RELEASE" : "DEBUG" }

    public static func name(of identification: OpenCoreIdentification) -> String {
        switch identification {
        case .identified(let build): "OpenCore \(build.version)"
        case .notRecognized: "OpenCore not recognized"
        case .notInstalled: "OpenCore not found"
        }
    }

    public static func name(of finding: RestoreBackup.WholePartitionDamaged.Finding) -> String {
        switch finding {
        case .fileSystem: "The file system has errors"
        case .unreadableFile: "Some files cannot be read"
        }
    }

    /// For the question whether to restore, nil if there is nothing to tell.
    public static func value(of target: RestoredTarget) -> String? {
        switch target {
        case .asInBackup: nil
        case .setTo3(let old): "\(old) in backup, set to 3"
        case .cannotChange: "Cannot be set to 3"
        }
    }

    public static func title(of check: Check, openCore: OpenCoreVersion) -> String {
        switch check {
        case .fileSystem: "File system"
        case .freeSpace: "Enough free space"
        case .matchesFolder: "Copied files match your folder"
        case .undamagedFiles: "No empty or damaged files"
        case .declaredFiles: "Files match config.plist"
        case .bundledDrivers: "Drivers match OpenCore"
        case .bootMenuFiles: "Boot menu files"
        case .vault: "Vault is off"
        case .serials: "No sample serial numbers"
        case .logSetting: "Log setting fits the drive"
        case .ocvalidate: "ocvalidate \(openCore)"
        }
    }

    public static func beforeCopy(isMounted: Bool) -> String {
        isMounted
            ? "This EFI is mounted. macOS will unmount it first, then ask for your password. This step only reads the EFI."
            : "This step only reads the EFI. macOS will ask for your password."
    }

    // MARK: How a write ended

    public static func title(of outcome: WriteOutcome, _ kind: AppModel.Writing.Kind) -> String {
        switch outcome {
        case .written: "Written and verified"
        case .restored: kind == .restoreOpenCore ? "EFI/OC restored and verified" : "Backup restored and verified"
        case .notWritten(.blocked): "macOS did not allow the write"
        case .notWritten(.changed): "The EFI has changed since it was copied"
        case .notWritten(.busy): "Another write is still running"
        case .notWritten(.cancelled): "Cancelled"
        case .notWritten(.appClosed): "The app was closed before the write began"
        case .notWritten(.refused): "The last check stopped the write"
        case .notWritten(.other): "The write did not start"
        case .rolledBack: "The write failed. Your original EFI was put back."
        case .damaged: "The EFI is damaged. Do not restart this Mac."
        case .interrupted: "The write was cut off. The EFI may be damaged."
        }
    }

    public static func details(of outcome: WriteOutcome, _ writing: AppModel.Writing, drive: String) -> String {
        let kind = writing.kind
        return switch outcome {
        case .written: "The EFI of \(drive) now matches your edited copy, byte for byte."
        case .restored where writing.setsTarget:
            "EFI/OC of \(drive) is again as it was in the backup, except Target, which is now 3. The files outside it have not changed."
        case .restored where kind == .restoreOpenCore: "EFI/OC of \(drive) is again as it was in the backup. The files outside it have not changed."
        case .restored: "The EFI of \(drive) now matches the backup, byte for byte."
        case .notWritten(.blocked): "Nothing was written. \(drive) still has its original EFI."
        case .notWritten(.changed): "Nothing was written. Copy the EFI again, then choose your folder again."
        case .notWritten(.busy): "Nothing was written. Wait until the other write has finished, then try again."
        case .notWritten(.cancelled), .notWritten(.appClosed): "Nothing was written."
        case .notWritten(.refused(let reason)): "Nothing was written. \(reason)"
        case .notWritten(.other): "Nothing was written. The log says why."
        case .rolledBack where kind != .edit: "\(drive) is as it was before the restore."
        case .rolledBack: "\(drive) matches the backup that was made before the edit. Your folder has not been changed."
        case .damaged: "Writing to \(drive) failed, and so did putting the original back. Restore the backup now."
        case .interrupted: "Restore the backup now. If this Mac starts from \(drive), do not restart it before that."
        }
    }
}
