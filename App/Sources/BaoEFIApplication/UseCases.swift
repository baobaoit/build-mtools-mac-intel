import BaoEFIDomain

/// Everything a person can do with the app.
public struct UseCases: Sendable {
    public let listPartitions: ListPartitions
    public let copyEFI: CopyEFI
    public let prepareOpenCore: PrepareOpenCore
    public let prepareEdit: PrepareEdit
    public let lookForReleases: LookForReleases
    public let endEdit: EndEdit
    public let writeEFI: WriteEFI
    public let resumeWrite: ResumeWrite
    public let restoreBackup: RestoreBackup
    public let forgetDamage: ForgetDamage
    public let manageBackups: ManageBackups
    public let preferences: any Preferences
    public let events: any EventLog
    private let backups: any BackupStore
    private let device: any EFIDevice

    public init(
        partitions: any PartitionSource, device: any EFIDevice, backups: any BackupStore, images: any ImageStore, configs: any ConfigEditor,
        folders: any PreparedFolderReader, releases: any ReleaseCatalogSource, validator: any Validator, time: any TimeSource, preferences: any Preferences,
        events: any EventLog
    ) {
        listPartitions = ListPartitions(source: partitions, time: time)
        copyEFI = CopyEFI(partitions: partitions, device: device, backups: backups, images: images, time: time)
        prepareOpenCore = PrepareOpenCore(images: images, releases: releases, validator: validator)
        prepareEdit = PrepareEdit(folders: folders, images: images, configs: configs, releases: releases, validator: validator)
        lookForReleases = LookForReleases(releases: releases)
        endEdit = EndEdit(backups: backups, images: images)
        writeEFI = WriteEFI(partitions: partitions, device: device, backups: backups, images: images)
        resumeWrite = ResumeWrite(device: device, backups: backups, time: time)
        restoreBackup = RestoreBackup(partitions: partitions, device: device, backups: backups, images: images, configs: configs, time: time)
        forgetDamage = ForgetDamage(partitions: partitions, backups: backups)
        manageBackups = ManageBackups(backups: backups)
        self.preferences = preferences
        self.events = events
        self.backups = backups
        self.device = device
    }

    /// Nil if the backup has been deleted, and its log with it.
    public func log(ofBackup id: String) async -> String? {
        guard let backup = try? await backups.backups().first(where: { $0.id == id }) else { return nil }
        return await device.log(of: backup)
    }

    public func log(of backup: Backup) async -> String {
        await device.log(of: backup)
    }
}
