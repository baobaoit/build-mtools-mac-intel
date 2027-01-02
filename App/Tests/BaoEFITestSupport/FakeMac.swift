import BaoEFIApplication
import BaoEFIDomain

/// How long something may take that needs no time at all, on a Mac that is busy with other tests.
let patience = Duration.seconds(20)

/// Stands in for the whole outside world and records every call in order.
actor FakeMac: PartitionSource, EFIDevice, BackupStore, ImageStore, ConfigEditor, PreparedFolderReader, ReleaseCatalogSource, Validator, TimeSource, Preferences {
    struct Failure: Error, Equatable {}

    private(set) var calls: [String] = []
    func record(_ call: String) { calls.append(call) }
    func clearCalls() { calls = [] }
    func set(_ change: @Sendable (isolated FakeMac) -> Void) { change(self) }

    /// Calls that start with this text wait until `resume()`, to look at the app in between.
    var pausePoint: String?
    private var waiting: [CheckedContinuation<Void, Never>] = []
    func resume() { pausePoint = nil; waiting.forEach { $0.resume() }; waiting = [] }
    func waitUntilPaused() async {
        let end = ContinuousClock.now + patience
        while waiting.isEmpty {
            // Better than waiting for ever, or looking at the app at the wrong time.
            precondition(.now < end, "The app never came to: \(pausePoint ?? "nothing")")
            await Task.yield()
        }
    }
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
    /// Whether the next reads of a config.plist fail. Later ones do not.
    var configReadsFail: [Bool] = []
    func configFile(in image: Image) async throws -> ConfigFile? {
        if !configReadsFail.isEmpty, configReadsFail.removeFirst() { throw Failure() }
        let config = try await contents(of: image)[EFIPath("config.plist")].map(Self.configFile)
        if let configOnImage, image.isWorkingCopy { return Self.configFile(configOnImage) }
        return config
    }
    func makeWorkingCopy(of backup: Backup) async throws { record("fresh working copy"); working = efi }
    func apply(_ changes: [ChangePlan.Change], from folder: FolderPath, config: ConfigFile, toWorkingCopyOf backup: Backup) async throws(ApplyFailure) {
        record("apply \(changes.map(\.path.name))")
        if let applyFailure { throw applyFailure }
        for change in changes {
            working = working.filter { EFIPath($0.key) != change.path && !EFIPath($0.key).isInside(change.path) }
            guard change.action != .remove else { continue }
            for (path, digest) in folderFiles where EFIPath(path) == change.path || EFIPath(path).isInside(change.path) { working[path] = digest }
            if change.path == EFIPath("config.plist") { working["config.plist"] = config.digest.description }
        }
        if let sabotage { working = sabotage }
    }
    func replaceOpenCore(inWorkingCopyOf current: Backup, with backup: Backup, config: ConfigFile?) async throws(ApplyFailure) {
        record("replace EFI/OC with \(backup.id)")
        if let applyFailure { throw applyFailure }
        working = backupFiles[backup.id] ?? [:]
        if let config { working["config.plist"] = config.digest.description }
        if let sabotage { working = sabotage }
    }
    var versionsOnEFI: [EFIPath: String] = [:]
    func kextVersions(in image: Image) async throws -> [EFIPath: String] { versionsOnEFI }
    var cannotCheckFileSystem = false
    func fileSystemError(in image: Image) async throws -> String? {
        record("check file system")
        if cannotCheckFileSystem { throw Failure() }
        return fileSystemMessage
    }
    func damagedFiles(in image: Image) async throws -> [EFIPath] { record("check files of \(image.isWorkingCopy ? "working copy" : "backup")"); return damaged }
    func digest(of image: Image) async -> FileDigest? { imageDigest }
    /// To look at it after the write.
    var keepsWorkingCopy = false
    func deleteWorkingCopy(of backup: Backup) async { record("delete working copy"); if !keepsWorkingCopy { working = [:] } }

    // config.plist. In the tests, its digest stands for its contents.
    struct Config: Equatable {
        /// Everything but the settings of the drive.
        var rest: String
        var values: DriveValues
    }
    /// By digest. A config.plist that is not here has the usual settings.
    var configs: [String: Config] = [:]
    /// What is really on the image, if it should differ from what its digest says.
    var configOnImage: FileDigest?
    var editingFails = false
    /// If the editor also changes something it should not.
    var editorIsCareless = false
    /// If the editor says that it has changed something, but has not.
    var editorIsLazy = false
    private static func configFile(_ digest: FileDigest) -> ConfigFile { ConfigFile(bytes: Array(digest.description.utf8), digest: digest) }
    private func config(_ file: ConfigFile) -> Config { configs[file.digest.description] ?? Config(rest: file.digest.description, values: .usual) }
    /// Of the working copy, as it was planned.
    var configOnCopy: Config? { working["config.plist"].map { config(Self.configFile(FileDigest($0))) } }
    func values(in config: ConfigFile) async -> DriveValues { self.config(config).values }
    func isSame(_ config: ConfigFile, as other: ConfigFile) async -> Bool { self.config(config).rest == self.config(other).rest }
    func replacing(_ values: [DriveKey: NewConfigValue], in file: ConfigFile) async throws -> ConfigFile {
        if editingFails { throw Failure() }
        if editorIsLazy { return file }
        func source(_ key: DriveKey, _ old: DriveValues) -> DriveValues {
            if case .copied(let other) = values[key] { config(other).values } else { old }
        }
        var new = config(file)
        let target = if case .number(let number) = values[.target] { number } else { source(.target, new.values).target }
        new.values = DriveValues(
            target: target, applePanic: source(.applePanic, new.values).applePanic, serials: source(.serialNumber, new.values).serials,
            model: new.values.model, isAutomatic: new.values.isAutomatic, unclearKeys: new.values.unclearKeys
        )
        if editorIsCareless { new.rest += "x" }
        // The same contents have the same digest.
        let digest = configs.first { $0.value == new }?.key ?? "\(file.digest)e\(configs.count)"
        configs[digest] = new
        return Self.configFile(FileDigest(digest))
    }

    // Prepared folder
    var folderFiles: [String: String] = [:]
    var config = ConfigDeclarations()
    var versionsInFolder: [EFIPath: String] = [:]
    /// Why the OpenCore.efi in the folder cannot be used, if so.
    var unusableOpenCore: UnusableFile.Reason?
    var resourcesProblem: UnusableFile?
    var unreadableFolder: UnreadableFolder?
    func read(_ folder: FolderPath) async throws(UnreadableFolder) -> PreparedFolder {
        record("read folder")
        await pause(at: "read folder")
        if let unreadableFolder { throw unreadableFolder }
        // Like the real one, which keeps the files of an upgrade apart.
        let isForUpgrade = { (path: String) in EFIPath(path) == EFIPath("OpenCore.efi") || EFIPath(path).isInside(EFIPath("Resources")) }
        let digest = folderFiles["OpenCore.efi"].map { FileDigest($0) }
        do { return PreparedFolder(
            files: try tree(folderFiles.filter { !isForUpgrade($0.key) }), config: config, configFile: Self.configFile(FileDigest(folderFiles["config.plist"] ?? "")),
            kextVersions: versionsInFolder, openCore: unusableOpenCore.map { .unusable($0) } ?? digest.map { .file($0) } ?? .none,
            upgradeFiles: Dictionary(uniqueKeysWithValues: folderFiles.filter { isForUpgrade($0.key) }.map { (EFIPath($0.key), FileDigest($0.value)) }),
            resourcesProblem: resourcesProblem
        ) } catch { throw UnreadableFolder(.noConfigPlist) }
    }

    // OpenCore releases and ocvalidate
    var releases = ReleaseCatalog([.v108])
    var newReleases: [ReleaseCatalog.Release] = []
    var downloadFailure: DownloadFailure?
    var installed: Set<OpenCoreVersion> = []
    /// What ocvalidate finds, in its own words or already understood.
    var messages: [String] = []
    var findings: [ConfigFinding] = []
    var validatorFails = false
    func catalog() async throws -> ReleaseCatalog { releases }
    func update() async throws(DownloadFailure) -> ReleaseCatalog {
        record("look for new releases")
        await pause(at: "look for new releases")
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
    func validateConfig(in image: Image, version: OpenCoreVersion) async throws -> [ConfigFinding] {
        record("ocvalidate \(version) on \(image.isWorkingCopy ? "working copy" : "backup")")
        if validatorFails { throw Failure() }
        return findings + messages.map { .other($0) }
    }

    // Preferences
    var lastFolder: FolderPath?
    func folder() async -> FolderPath? { lastFolder }
    func remember(_ folder: FolderPath) async { record("remember folder"); lastFolder = folder }

    // Time
    func now() async -> Timestamp { Timestamp(secondsSince1970: 1_798_000_000) }
    func waitBeforeAskingAgain() async throws { record("wait") }
}

/// Every event happens at the same time.
struct FakeLog: EventLog {
    var old: [LogEntry] = []
    let path = "/Users/me/Library/Application Support/BaoEFI/app.log"
    func add(_ event: LogEvent) -> LogEntry { LogEntry(time: Timestamp(secondsSince1970: 1_798_000_000), event: event) }
    func earlier() async -> [LogEntry] { old }
}

extension DriveValues {
    /// Of a drive that needs nothing special: fine on every drive, and the same everywhere.
    static let usual = with()

    static func with(
        target: Int? = 3, applePanic: Bool? = true, serials: SerialNumbers? = .mine, model: String? = "MacBookPro16,2", automatic: Bool = true, unclear: [DriveKey] = []
    ) -> DriveValues {
        DriveValues(target: target, applePanic: applePanic, serials: serials, model: model, isAutomatic: automatic, unclearKeys: unclear)
    }
}

/// All made up, or the samples of OpenCore.
extension SerialNumbers {
    static let sample = SerialNumbers(mlb: "M0000000000000001", rom: [0x11, 0x22, 0x33, 0x44, 0x55, 0x66], serialNumber: "W00000000001", uuid: "00000000-0000-0000-0000-000000000000")
    static let mine = SerialNumbers(mlb: "C02TESTTESTTEST01", rom: [0, 1, 2, 3, 4, 5], serialNumber: "C02TESTTEST1", uuid: "11111111-2222-4333-8444-555555555555")
    static let others = SerialNumbers(mlb: "C02OTHEROTHEROT02", rom: [6, 7, 8, 9, 10, 11], serialNumber: "C02OTHEROTH2", uuid: "66666666-7777-4888-9999-000000000000")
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
