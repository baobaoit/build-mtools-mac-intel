import BaoEFIApplication
import BaoEFIInfrastructure
import BaoEFIPresentation
import Foundation

extension AppModel {
    /// The only one, shared by the window and the app delegate.
    static let live = AppModel(useCases: .live)
}

extension UseCases {
    /// Connected to the real drives, files and tools. efi-safe and mtools are inside the app.
    static var live: UseCases {
        // See scripts/build-app.sh.
        let included = (Bundle.main.resourceURL ?? Bundle.main.bundleURL).appending(path: "bin")
        let tools = Toolbox(efiSafe: included.appending(path: "efi-safe").path, path: "\(included.path):/usr/bin:/bin:/usr/sbin:/sbin")
        let folders = AppFolders(root: .applicationSupportDirectory.appending(path: "BaoEFI"))
        return UseCases(
            partitions: DiskutilPartitions(tools: tools), device: EFISafeDevice(tools: tools, folders: folders), backups: FileBackupStore(folders: folders),
            images: MtoolsImageStore(tools: tools, folders: folders), configs: ConfigPlistEditor(), folders: FolderReader(),
            releases: GitHubReleases(tools: tools, folders: folders),
            validator: OCValidate(tools: tools, folders: folders), time: SystemTime(), preferences: StoredPreferences()
        )
    }
}
