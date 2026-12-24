import BaoEFIDomain

/// Deletes copies that are no longer needed. Each is as large as the whole partition. Backups stay.
public struct EndEdit: Sendable {
    private let backups: any BackupStore
    private let images: any ImageStore

    public init(backups: any BackupStore, images: any ImageStore) {
        self.backups = backups
        self.images = images
    }

    public func callAsFunction(_ backup: Backup) async {
        await images.deleteWorkingCopy(of: backup)
    }

    /// For copies that were left behind when the app quit. Call this only while nothing is being copied or edited.
    public func deleteLeftovers() async {
        await backups.removeForgottenDrafts()
        for backup in (try? await backups.backups()) ?? [] { await images.deleteWorkingCopy(of: backup) }
    }
}
