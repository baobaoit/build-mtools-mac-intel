import BaoEFIApplication
import BaoEFIDomain

/// Stands in for the whole outside world and records every call in order.
actor FakeMac: PartitionSource, EFIDevice, BackupStore, ImageStore, PreparedFolderReader, ReleaseCatalogSource, Validator, TimeSource, Preferences {
    struct Failure: Error, Equatable {}

    private(set) var calls: [String] = []
    func record(_ call: String) { calls.append(call) }
    func clearCalls() { calls = [] }
    func set(_ change: @Sendable (isolated FakeMac) -> Void) { change(self) }

    /// Calls that start with this text wait until `resume()`, to look at the app in between.
    var pausePoint: String?
    private var waiting: [CheckedContinuation<Void, Never>] = []
    func resume() { pausePoint = nil; waiting.forEach { $0.resume() }; waiting = [] }
    func waitUntilPaused() async { while waiting.isEmpty { await Task.yield() } }
    private func pause(at call: String) async {
        guard let pausePoint, call.hasPrefix(pausePoint) else { return }
        await withCheckedContinuation { waiting.append($0) }
    }

    // Partitions
    var connected: [EFIPartition] = [.ssd, .usb]
    private let (changeStream, changeSignal) = AsyncStream.makeStream(of: Void.self)
    var listFails = false
    func partitions() async throws -> [EFIPartition] {
        let found = connected
        await pause(at: "list drives")
        if listFails { throw Failure() }
        return found
    }
    func changes() async -> AsyncStream<Void> { changeStream }
    func connect(_ partitions: [EFIPartition]) { connected = partitions; changeSignal.yield() }
    func finishChanges() { changeSignal.finish() }

    // Device
    var copyFailure: CopyFailure?
    var outcome = WriteOutcome.written
    var statuses: [WriteStatus] = []
    func copy(_ partition: EFIPartition, to draft: BackupDraft, onStage: @escaping StageHandler) async throws(CopyFailure) -> FileDigest {
        record("copy \(partition.device)")
        onStage(.reading)
        await pause(at: "copy")
        if let copyFailure { throw copyFailure }
        return FileDigest("0123")
    }
    private(set) var lastRequest: WriteRequest?
    func write(_ request: WriteRequest, onStage: @escaping StageHandler) async -> WriteOutcome {
        lastRequest = request
        record("write \(request.partition.device)")
        onStage(.writing)
        await pause(at: "write")
        return outcome
    }
    func restore(_ backup: Backup, to partition: EFIPartition, onStage: @escaping StageHandler) async -> WriteOutcome {
        record("restore \(backup.id) to \(partition.device)")
        onStage(.writing)
        await pause(at: "restore")
        return outcome
    }
    func status(of write: PendingWrite) async -> WriteStatus {
        record("status")
        await pause(at: "status")
        return statuses.isEmpty ? .notStarted : statuses.removeFirst()
    }

    func log(of backup: Backup) async -> String { "log of \(backup.id)" }

    // Backups
    var saved: [Backup] = []
    func removeForgottenDrafts() async { record("remove forgotten drafts") }
    var saveFails = false
    var backupDigest: FileDigest? = FileDigest("0123")
    var exportDigest = FileDigest("0123")
    var pending: PendingWrite?
    func backups() async throws -> [Backup] { saved }
    func newDraft() async throws -> BackupDraft { record("new draft"); return BackupDraft(id: "draft") }
    func discard(_ draft: BackupDraft) async { record("discard \(draft.id)") }
    func save(_ backup: Backup) async throws {
        record("save \(backup.id)")
        if saveFails { throw Failure() }
        saved.removeAll { $0.id == backup.id }
        saved.append(backup)
    }
    func delete(_ backup: Backup) async throws { record("delete \(backup.id)"); saved.removeAll { $0.id == backup.id } }
    func digest(of backup: Backup) async -> FileDigest? { backupDigest }
    func export(_ backup: Backup, to folder: FolderPath) async throws -> FileDigest {
        record("export \(backup.id) to \(folder.path)")
        await pause(at: "export")
        return exportDigest
    }
    var recordIsUnreadable = false
    var newestWrite: PendingWrite?
    func pendingWrite() async throws -> PendingWrite? {
        if recordIsUnreadable { throw UnreadableRecord() }
        return pending
    }
    func newestWrite() async -> PendingWrite? { newestWrite }
    /// Fails after the partition was written, when the result should be stored.
    var storingResultFails = false
    var space: Int? = 1000
    func freeSpace() async -> Int? { space }
    func setPendingWrite(_ write: PendingWrite?) async throws {
        if storingResultFails, calls.contains(where: { $0.hasPrefix("write ") || $0.hasPrefix("restore ") }) { throw Failure() }
        record(write == nil ? "forget write" : "remember write")
        pending = write
        recordIsUnreadable = false
    }

    // Images
    var efi: [String: String] = [:]
    /// The files in backups that differ from those on the EFI, by the id of the backup.
    var backupFiles: [String: [String: String]] = [:]
    var efiUnreadable = false
    /// What apply really leaves on the image, if it should differ from the plan.
    var sabotage: [String: String]?
    var applyFailure: ApplyFailure?
    var fileSystemMessage: String?
    var damaged: [EFIPath] = []
    var imageDigest: FileDigest? = FileDigest("4567")
    private var working: [String: String] = [:]
    func contents(of image: Image) async throws -> FileTree {
        switch image {
        case .original(let backup):
            if let files = backupFiles[backup.id] { return try tree(files) }
            if efiUnreadable { throw Failure() }
            return try tree(efi)
        case .workingCopy: return try tree(working)
        }
    }
    func makeWorkingCopy(of backup: Backup) async throws { record("fresh working copy"); working = efi }
    func apply(_ changes: [ChangePlan.Change], from folder: FolderPath, toWorkingCopyOf backup: Backup) async throws(ApplyFailure) {
        record("apply \(changes.map(\.path.name))")
        if let applyFailure { throw applyFailure }
        for change in changes {
            working = working.filter { EFIPath($0.key) != change.path && !EFIPath($0.key).isInside(change.path) }
            guard change.action != .remove else { continue }
            for (path, digest) in folderFiles where EFIPath(path) == change.path || EFIPath(path).isInside(change.path) { working[path] = digest }
        }
        if let sabotage { working = sabotage }
    }
    func replaceOpenCore(inWorkingCopyOf current: Backup, with backup: Backup) async throws(ApplyFailure) {
        record("replace EFI/OC with \(backup.id)")
        if let applyFailure { throw applyFailure }
        working = sabotage ?? backupFiles[backup.id] ?? [:]
    }
    var versionsOnEFI: [EFIPath: String] = [:]
    func kextVersions(in image: Image) async throws -> [EFIPath: String] { versionsOnEFI }
    func fileSystemError(in image: Image) async throws -> String? { record("check file system"); return fileSystemMessage }
    func damagedFiles(in image: Image) async throws -> [EFIPath] { record("check files of \(image.isWorkingCopy ? "working copy" : "backup")"); return damaged }
    func digest(of image: Image) async -> FileDigest? { imageDigest }
    func deleteWorkingCopy(of backup: Backup) async { record("delete working copy"); working = [:] }

    // Prepared folder
    var folderFiles: [String: String] = [:]
    var config = ConfigDeclarations()
    var versionsInFolder: [EFIPath: String] = [:]
    var unreadableFolder: UnreadableFolder?
    func read(_ folder: FolderPath) async throws(UnreadableFolder) -> PreparedFolder {
        record("read folder")
        await pause(at: "read folder")
        if let unreadableFolder { throw unreadableFolder }
        do { return PreparedFolder(files: try tree(folderFiles), config: config, kextVersions: versionsInFolder) } catch { throw UnreadableFolder(.noConfigPlist) }
    }

    // OpenCore releases and ocvalidate
    var releases = ReleaseCatalog([.v108])
    var newReleases: [ReleaseCatalog.Release] = []
    var downloadFailure: DownloadFailure?
    var installed: Set<OpenCoreVersion> = []
    var messages: [String] = []
    var validatorFails = false
    func catalog() async throws -> ReleaseCatalog { releases }
    func update() async throws(DownloadFailure) -> ReleaseCatalog {
        record("look for new releases")
        if let downloadFailure { throw downloadFailure }
        releases = releases.adding(newReleases)
        return releases
    }
    func isInstalled(for version: OpenCoreVersion) async -> Bool { installed.contains(version) }
    func install(for version: OpenCoreVersion) async throws(DownloadFailure) {
        record("download ocvalidate \(version)")
        await pause(at: "download")
        if let downloadFailure { throw downloadFailure }
        installed.insert(version)
    }
    func validateConfig(in image: Image, version: OpenCoreVersion) async throws -> [String] {
        record("ocvalidate \(version) on \(image.isWorkingCopy ? "working copy" : "backup")")
        if validatorFails { throw Failure() }
        return messages
    }

    // Preferences
    var lastFolder: FolderPath?
    func folder() async -> FolderPath? { lastFolder }
    func remember(_ folder: FolderPath) async { record("remember folder"); lastFolder = folder }

    // Time
    func now() async -> Timestamp { Timestamp(secondsSince1970: 1_798_000_000) }
    func waitBeforeAskingAgain() async throws { record("wait") }
}

extension Image {
    var isWorkingCopy: Bool { if case .workingCopy = self { true } else { false } }
}

extension EFIPartition {
    static let ssd = EFIPartition(id: PartitionID("AAAA-1"), device: "disk0s1", driveName: "Internal SSD", connection: .internal, size: 200, isMounted: false)
    static let usb = EFIPartition(id: PartitionID("BBBB-2"), device: "disk4s1", driveName: "USB Drive", connection: .usb, size: 200, isMounted: false)
}

extension Backup {
    static func sample(of partition: EFIPartition = .ssd, id: String = "old", isKnownGood: Bool = false) -> Backup {
        Backup(id: id, partition: partition.id, size: partition.size, digest: FileDigest("0123"), createdAt: Timestamp(secondsSince1970: 1_797_000_000), isKnownGood: isKnownGood)
    }
}

extension ReleaseCatalog.Release {
    static let v108 = ReleaseCatalog.Release(version: OpenCoreVersion("1.0.8")!, type: .release, openCore: FileDigest("a8"), openRuntime: FileDigest("b8"))
    static let v109 = ReleaseCatalog.Release(version: OpenCoreVersion("1.0.9")!, type: .release, openCore: FileDigest("a9"), openRuntime: FileDigest("b9"))
}

func tree(_ files: [String: String]) throws -> FileTree {
    try FileTree(files: files.filter { !$0.key.hasSuffix("/") }.map { (EFIPath($0.key), FileDigest($0.value)) },
                 folders: files.keys.filter { $0.hasSuffix("/") }.map { EFIPath($0) })
}
