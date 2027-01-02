import BaoEFIDomain

// What the use cases need from the outside world. The infrastructure layer provides it.

public protocol PartitionSource: Sendable {
    func partitions() async throws -> [EFIPartition]
    /// Yields each time a drive may have been connected or removed.
    func changes() async -> AsyncStream<Void>
}

/// The only way to a real partition: `efi-safe`.
public protocol EFIDevice: Sendable {
    /// Copies a partition into a draft and returns the digest of the copy.
    func copy(_ partition: EFIPartition, to draft: BackupDraft, onStage: @escaping StageHandler) async throws(CopyFailure) -> FileDigest
    /// Writes the working copy of the request's backup.
    func write(_ request: WriteRequest, onStage: @escaping StageHandler) async -> WriteOutcome
    func restore(_ backup: Backup, to partition: EFIPartition, onStage: @escaping StageHandler) async -> WriteOutcome
    /// Writes continue when the app quits, so their state can always be asked for.
    func status(of write: PendingWrite) async -> WriteStatus
    /// The messages of all writes with this backup, for the person to read.
    func log(of backup: Backup) async -> String
}

public protocol BackupStore: Sendable {
    func backups() async throws -> [Backup]
    func newDraft() async throws -> BackupDraft
    func discard(_ draft: BackupDraft) async
    /// Drafts of copies that were cut off when the app quit. Backups stay.
    func removeForgottenDrafts() async
    /// Turns a draft into a backup once it has reached the disk, or stores a changed mark.
    func save(_ backup: Backup) async throws
    func delete(_ backup: Backup) async throws
    /// The digest of the backup file as it is now, nil if it cannot be read.
    func digest(of backup: Backup) async -> FileDigest?
    /// Copies the backup to another folder and returns the digest of the new file, read back from its drive.
    func export(_ backup: Backup, to folder: FolderPath) async throws -> FileDigest
    /// On the disk that holds the backups, nil if unknown.
    func freeSpace() async -> Int?
    /// Throws `UnreadableRecord` rather than forgetting a write whose record cannot be read.
    func pendingWrite() async throws -> PendingWrite?
    /// The write with the newest log, to find out what an unreadable record was about. Nil if that log
    /// has been put away: then it is not known whether its damage was repaired.
    func newestWrite() async -> PendingWrite?
    func setPendingWrite(_ write: PendingWrite?) async throws
}

/// Images on this Mac. Nothing here touches a real partition.
public protocol ImageStore: Sendable {
    /// The files in `EFI/OC`.
    func contents(of image: Image) async throws -> FileTree
    /// `EFI/OC/config.plist`, nil if there is none.
    func configFile(in image: Image) async throws -> ConfigFile?
    /// The version of each outermost kext, by path in `EFI/OC`. Kexts without a readable version are left out.
    func kextVersions(in image: Image) async throws -> [EFIPath: String]
    /// Creates a fresh working copy from the backup, replacing an earlier one.
    func makeWorkingCopy(of backup: Backup) async throws
    /// - Parameter config: goes to the copy instead of the config.plist in the folder.
    func apply(_ changes: [ChangePlan.Change], from folder: FolderPath, config: ConfigFile, toWorkingCopyOf backup: Backup) async throws(ApplyFailure)
    /// Makes `EFI/OC` in the working copy of `current` the one of another backup. Nothing else changes.
    /// - Parameter config: goes to the copy instead of the config.plist in the backup.
    func replaceOpenCore(inWorkingCopyOf current: Backup, with backup: Backup, config: ConfigFile?) async throws(ApplyFailure)
    /// Nil if the file system is fine.
    func fileSystemError(in image: Image) async throws -> String?
    /// Files that are not empty but cut off or unreadable, such as half a kext binary or a broken plist.
    func damagedFiles(in image: Image) async throws -> [EFIPath]
    func digest(of image: Image) async -> FileDigest?
    func deleteWorkingCopy(of backup: Backup) async
}

/// Works on the text of a config.plist. It neither reads nor writes the file itself.
public protocol ConfigEditor: Sendable {
    func values(in config: ConfigFile) async -> DriveValues
    /// The same text with other values for these keys. Every other byte stays as it is.
    /// Throws rather than guessing if one of them is not there exactly once.
    func replacing(_ values: [DriveKey: NewConfigValue], in config: ConfigFile) async throws -> ConfigFile
    /// Whether two files are the same byte by byte, apart from the settings of the drive.
    func isSame(_ config: ConfigFile, as other: ConfigFile) async -> Bool
}

public protocol PreparedFolderReader: Sendable {
    func read(_ folder: FolderPath) async throws(UnreadableFolder) -> PreparedFolder
}

public protocol ReleaseCatalogSource: Sendable {
    func catalog() async throws -> ReleaseCatalog
    /// Looks for releases that are newer than the known ones.
    func update() async throws(DownloadFailure) -> ReleaseCatalog
}

public protocol Validator: Sendable {
    func isInstalled(for version: OpenCoreVersion) async -> Bool
    func install(for version: OpenCoreVersion) async throws(DownloadFailure)
    /// Checks the config.plist inside an image. Returns what ocvalidate found, nothing if it is fine.
    func validateConfig(in image: Image, version: OpenCoreVersion) async throws -> [ConfigFinding]
}

/// What the app remembers for the person's convenience.
public protocol Preferences: Sendable {
    func folder() async -> FolderPath?
    func remember(_ folder: FolderPath) async
}

public protocol TimeSource: Sendable {
    func now() async -> Timestamp
    func waitBeforeAskingAgain() async throws
}
