import BaoEFIDomain

/// Everything a person can do with the app.
public struct UseCases: Sendable {
    public let listPartitions: ListPartitions
    public let copyEFI: CopyEFI
    public let prepareOpenCore: PrepareOpenCore
    public let prepareEdit: PrepareEdit
    public let endEdit: EndEdit
    public let writeEFI: WriteEFI
    public let resumeWrite: ResumeWrite
    public let restoreBackup: RestoreBackup
    public let forgetDamage: ForgetDamage
    public let manageBackups: ManageBackups
    public let preferences: any Preferences
    private let device: any EFIDevice

    public init(
        partitions: any PartitionSource, device: any EFIDevice, backups: any BackupStore, images: any ImageStore, configs: any ConfigEditor,
        folders: any PreparedFolderReader, releases: any ReleaseCatalogSource, validator: any Validator, time: any TimeSource, preferences: any Preferences
    ) {
        listPartitions = ListPartitions(source: partitions, time: time)
        copyEFI = CopyEFI(partitions: partitions, device: device, backups: backups, images: images, time: time)
        prepareOpenCore = PrepareOpenCore(images: images, releases: releases, validator: validator)
        prepareEdit = PrepareEdit(folders: folders, images: images, configs: configs, releases: releases, validator: validator)
        endEdit = EndEdit(backups: backups, images: images)
        writeEFI = WriteEFI(partitions: partitions, device: device, backups: backups, images: images)
        resumeWrite = ResumeWrite(device: device, backups: backups, time: time)
        restoreBackup = RestoreBackup(partitions: partitions, device: device, backups: backups, images: images, configs: configs, time: time)
        forgetDamage = ForgetDamage(partitions: partitions, backups: backups)
        manageBackups = ManageBackups(backups: backups)
        self.preferences = preferences
        self.device = device
    }

    public func log(of backup: Backup) async -> String {
        await device.log(of: backup)
    }
}
