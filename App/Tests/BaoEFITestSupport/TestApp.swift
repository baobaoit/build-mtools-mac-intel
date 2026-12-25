import BaoEFIApplication
import BaoEFIDomain
import BaoEFIPresentation

/// The app with a fake outside world: an EFI with OpenCore 1.0.8 and an old Lilu, and a folder with a new one.
@MainActor
struct TestApp {
    let mac = FakeMac()
    let model: AppModel
    nonisolated static let folder = FolderPath("/Users/me/OC")
    nonisolated static let lilu = ConfigDeclarations.Kext(bundle: EFIPath("Lilu.kext"), executable: nil, infoPlist: EFIPath("Contents/Info.plist"), isEnabled: true)

    init() async {
        model = AppModel(useCases: UseCases(
            partitions: mac, device: mac, backups: mac, images: mac, configs: mac, folders: mac, releases: mac, validator: mac, time: mac, preferences: mac
        ))
        await mac.set {
            $0.efi = ["OpenCore.efi": "a8", "config.plist": "1", "Kexts/Lilu.kext/Contents/Info.plist": "1"]
            // The backups that some tests start with.
            for id in ["old", "older", "good"] { $0.backupFiles[id] = ["OpenCore.efi": "a8", "config.plist": "0"] }
            $0.folderFiles = ["config.plist": "2", "Kexts/Lilu.kext/Contents/Info.plist": "2"]
            $0.config = ConfigDeclarations(kexts: [Self.lilu])
        }
    }

    enum Place: Int { case start, identified, folder, edited, review, written }

    /// Goes through the app like a person would.
    func go(to place: Place) async {
        await model.launch()
        await mac.finishChanges()
        await model.followPartitions()
        if place.rawValue >= Place.identified.rawValue { await model.copy() }
        if place.rawValue >= Place.folder.rawValue { await model.continueToEdit() }
        if place.rawValue >= Place.edited.rawValue { await model.chooseFolder(Self.folder) }
        if place.rawValue >= Place.review.rawValue { model.review() }
        if place.rawValue >= Place.written.rawValue { await model.write() }
    }

    /// Whether something that the app does on its own happens at all.
    func eventually(_ happened: () -> Bool) async -> Bool {
        let end = ContinuousClock.now + patience
        while !happened() { if .now > end { return false }; await Task.yield() }
        return true
    }

    /// Looks at the app in the middle of an action.
    func during(_ call: String, _ action: @escaping @MainActor @Sendable () async -> Void, look: () async -> Void) async {
        await mac.set { $0.pausePoint = call }
        let task = Task { await action() }
        await mac.waitUntilPaused()
        // Lets the stages arrive.
        for _ in 1...50 { await Task.yield() }
        await look()
        await mac.resume()
        await task.value
    }
}
