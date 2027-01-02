import AppKit
import BaoEFIApplication
import BaoEFIDomain
import BaoEFIPresentation
@testable import BaoEFITestSupport
import BaoEFIViews
import SwiftUI

/// Draws every screen with made-up data, to compare them with the approved pictures.
/// Usage: BaoEFIScreens <folder for the pictures>
@main
struct Screens {
    @MainActor
    static func main() {
        guard CommandLine.arguments.count == 2 else { fatalError("Usage: BaoEFIScreens <folder>") }
        let folder = URL(filePath: CommandLine.arguments[1], directoryHint: .isDirectory)
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        Task {
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                var tooSmall: [String] = []
                for screen in all { tooSmall += try await draw(screen, to: folder) }
                guard tooSmall.isEmpty else {
                    print("Smaller than they should be: \(tooSmall.joined(separator: ", "))")
                    exit(1)
                }
                exit(0)
            } catch {
                print("Could not draw the screens: \(error)")
                exit(1)
            }
        }
        app.run()
    }

    struct Screen {
        let name: String
        /// The app starts with this size. A window never gets smaller than its content allows.
        var width: CGFloat = 1160
        var height: CGFloat = 760
        /// The log window instead of the main one.
        var isLog = false
        /// Brings the app to this screen.
        let prepare: @MainActor (TestApp) async -> Void
    }

    @MainActor
    static let all: [Screen] = [
        Screen(name: "01-copy") { await $0.go(to: .start) },
        Screen(name: "02-getting-ready") { app in
            await app.go(to: .start)
            await app.pause(at: "download") { await app.model.copy() }
        },
        Screen(name: "03-not-recognized") { app in
            await app.mac.set { $0.efi["OpenCore.efi"] = "77" }
            await app.go(to: .identified)
        },
        Screen(name: "04-choose-folder") { await $0.go(to: .folder) },
        Screen(name: "05-edit") { await $0.go(to: .edited) },
        // As narrow as the window can be.
        Screen(name: "05b-edit-narrow", width: 1010) { await $0.go(to: .edited) },
        Screen(name: "05c-edit-sets-target") { app in
            await app.mac.set { $0.configs["1"]?.values = .with(target: 65, applePanic: false) }
            await app.go(to: .edited)
        },
        Screen(name: "05d-edit-usb") { app in
            await app.mac.set { $0.configs["1"]?.values = .with(target: 65, applePanic: false) }
            await app.go(to: .start)
            app.model.select(EFIPartition.demoUSB.id)
            await app.model.copy()
            await app.model.continueToEdit()
            await app.model.chooseFolder(TestApp.folder)
        },
        // As small as the window can be. The content scrolls.
        Screen(name: "05e-edit-smallest", width: 1010, height: 480) { await $0.go(to: .edited) },
        Screen(name: "05f-upgrade-offered", height: 900) { app in
            await app.addUpgrade()
            await app.mac.set { $0.findings = [.unusedKey("HideVerbose", in: "Drivers")] }
            await app.go(to: .edited)
        },
        Screen(name: "05g-upgrade-blocked", height: 1240) { await $0.goToBlockedUpgrade() },
        Screen(name: "05h-upgrade-ready", height: 1000) { await $0.goToUpgrade() },
        Screen(name: "05i-opencore-older", height: 900) { app in
            await app.addUpgrade()
            await app.mac.set { $0.efi.merge(["OpenCore.efi": "a9", "Drivers/OpenRuntime.efi": "b9", "Drivers/OpenCanopy.efi": "c9"]) { $1 }; $0.folderFiles["OpenCore.efi"] = "a7" }
            await app.go(to: .edited)
        },
        Screen(name: "05j-opencore-not-recognized", height: 900) { app in
            await app.mac.set { $0.folderFiles["OpenCore.efi"] = "ff" }
            await app.go(to: .edited)
        },
        Screen(name: "05k-opencore-damaged", height: 900) { app in
            await app.mac.set { $0.unusableOpenCore = .damaged }
            await app.go(to: .edited)
        },
        Screen(name: "05l-upgrade-offline") { app in
            await app.go(to: .start)
            await app.addUpgrade()
            await app.mac.set { $0.installed = [OpenCoreVersion("1.0.7")!]; $0.downloadFailure = .offline }
            await app.goToUpgrade()
        },
        // The longest content there is.
        Screen(name: "05m-upgrade-blocked-smallest", width: 1010, height: 480) { await $0.goToBlockedUpgrade() },
        Screen(name: "06-blocked") { app in
            await app.mac.set {
                $0.folderFiles["Drivers/OpenRuntime.efi"] = "05"
                $0.messages = ["Lilu.kext is loaded at Kernel->Add[0], but DisableLinkeditJettison is not enabled at Kernel->Quirks!"]
            }
            await app.go(to: .edited)
        },
        Screen(name: "06b-sample-serials") { app in
            await app.mac.set { $0.configs["1"]?.values = .with(serials: .sample) }
            await app.go(to: .edited)
        },
        Screen(name: "06c-choose-settings", width: 1010) { app in
            await app.mac.set {
                $0.configs["1"]?.values = .with(applePanic: nil, unclear: [.applePanic])
                $0.configs["2"]?.values = .with(target: 65, serials: .sample, model: "MacBookPro16,4")
            }
            await app.go(to: .edited)
        },
        Screen(name: "06d-missing-keys", height: 940) { app in
            await app.mac.set {
                let drivers = ["OpenRuntime.efi", "HfsPlus.efi"].map { ConfigDeclarations.File(path: EFIPath($0), isEnabled: true, lacksHideVerbose: true) }
                $0.config = ConfigDeclarations(kexts: $0.config.kexts, acpi: $0.config.acpi, drivers: drivers)
                $0.findings = [.missingKey("HideVerbose", in: "Drivers"), .missingKey("ClearTaskSwitchBit", in: "Quirks"), .missingKey("Unload", in: "UEFI")]
            }
            await app.go(to: .edited)
        },
        Screen(name: "06e-unused-key") { app in
            await app.mac.set { $0.findings = [.unusedKey("DeviceColors", in: "Generic")] }
            await app.go(to: .edited)
        },
        Screen(name: "07-review") { await $0.go(to: .review) },
        Screen(name: "07b-review-automatic-was-off", width: 1010) { app in
            await app.mac.set { $0.configs["1"]?.values = .with(automatic: false) }
            await app.go(to: .edited)
            await app.model.choose(.efi, for: .serials)
            app.model.review()
        },
        Screen(name: "07c-review-smallest", width: 1010, height: 480) { await $0.go(to: .review) },
        Screen(name: "07d-review-upgrade", height: 900) { app in
            await app.goToUpgrade()
            app.model.review()
        },
        Screen(name: "07e-review-upgrade-smallest", width: 1010, height: 480) { app in
            await app.goToUpgrade()
            app.model.review()
        },
        Screen(name: "08-writing") { app in
            await app.go(to: .review)
            await app.pause(at: "write") { await app.model.write() }
        },
        Screen(name: "09-done") { await $0.go(to: .written) },
        Screen(name: "10-write-failed") { app in
            await app.mac.set { $0.outcome = .rolledBack }
            await app.go(to: .written)
        },
        Screen(name: "10b-damaged") { app in
            await app.mac.set { $0.outcome = .damaged }
            await app.go(to: .written)
        },
        Screen(name: "11-restore") { app in
            await app.go(to: .start)
            await app.model.askToRestore(app.model.backups[0])
        },
        Screen(name: "11b-restore-whole-partition") { app in
            await app.mac.set { $0.fileSystemMessage = "bad chain" }
            await app.go(to: .start)
            await app.model.askToRestore(app.model.backups[0])
            await app.model.restore()
        },
        Screen(name: "11c-last-write-unknown") { app in
            await app.mac.set { $0.recordIsUnreadable = true }
            await app.go(to: .start)
        },
        Screen(name: "11d-restore-sets-target") { app in
            await app.mac.set { $0.configs["0"] = .init(rest: "0", values: .with(target: 65)) }
            await app.go(to: .start)
            await app.model.askToRestore(app.model.backups[0])
        },
        Screen(name: "11e-restore-cannot-set-target") { app in
            await app.mac.set { $0.configs["0"] = .init(rest: "0", values: .with(target: nil, unclear: [.target])) }
            await app.go(to: .start)
            await app.model.askToRestore(app.model.backups[0])
        },
        Screen(name: "11f-restored-target-65") { app in
            await app.mac.set {
                $0.configs["0"] = .init(rest: "0", values: .with(target: 65))
                $0.fileSystemMessage = "bad chain"
            }
            await app.go(to: .start)
            await app.model.askToRestore(app.model.backups[0])
            await app.model.restore()
            await app.mac.set { $0.fileSystemMessage = nil; $0.outcome = .restored }
            await app.model.restore()
        },
        Screen(name: "12-cloned-drives") { app in
            await app.mac.set {
                var clone = EFIPartition.demoSSD
                clone.device = "disk5s1"
                $0.connected = [.demoSSD, clone, .demoUSB]
            }
            await app.go(to: .start)
        },
        Screen(name: "13-refreshing") { app in
            await app.go(to: .start)
            await app.pause(at: "list drives") { await app.model.refresh() }
        },
        Screen(name: "13b-refresh-failed") { app in
            await app.go(to: .start)
            await app.mac.set { $0.listFails = true }
            await app.model.refresh()
        },
        Screen(name: "14-log", width: 760, height: 500, isLog: true) { app in
            await app.mac.set { $0.messages = ["Lilu.kext is loaded at Kernel->Add[0], but DisableLinkeditJettison is not enabled at Kernel->Quirks!"] }
            await app.go(to: .edited)
            await app.mac.set { $0.messages = [] }
            await app.model.reload()
            app.model.review()
            await app.model.write()
        },
    ]

    /// Returns the names of the pictures that are too small.
    @MainActor
    private static func draw(_ screen: Screen, to folder: URL) async throws -> [String] {
        var tooSmall: [String] = []
        let app = await TestApp()
        await app.fillWithDemoData()
        await screen.prepare(app)

        for (suffix, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            // A window of its own, as if the app had been opened in that mode.
            let window = ActiveWindow(
                contentRect: NSRect(x: 0, y: 0, width: screen.width, height: screen.height),
                styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false
            )
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: appearance)
            window.contentViewController = screen.isLog
                ? NSHostingController(rootView: LogWindow(model: app.model)) : NSHostingController(rootView: MainView(model: app.model))
            window.title = screen.isLog ? "Log" : "BaoEFI"
            window.setContentSize(NSSize(width: screen.width, height: screen.height))
            window.center()
            window.makeKeyAndOrderFront(nil)
            NSApplication.shared.activate()
            let name = "\(screen.name)-\(suffix)"
            var (picture, file) = try await shoot(window, name)
            // On a slow Mac the first window can still be empty. tests/screens.sh fails if it stays like that.
            for _ in 0..<5 where file.count < 20_000 {
                print("\(name) is still empty")
                (picture, file) = try await shoot(window, name)
            }
            try file.write(to: folder.appending(path: "\(name).png"))
            // The size of the picture, not of the window: a part outside of the screen could be missing.
            let width = CGFloat(picture.pixelsWide) / window.backingScaleFactor, height = CGFloat(picture.pixelsHigh) / window.backingScaleFactor
            print("\(name): \(Int(width)) x \(Int(height)), \(file.count) bytes")
            if width < screen.width || height < screen.height { tooSmall.append(name) }
            window.orderOut(nil)
        }
        await app.mac.resume()
        return tooSmall
    }

    /// The picture, after the window had some time to draw itself.
    @MainActor
    private static func shoot(_ window: NSWindow, _ name: String) async throws -> (NSBitmapImageRep, Data) {
        try await Task.sleep(for: .milliseconds(900))
        guard let picture = window.picture(), let file = picture.representation(using: .png, properties: [:]) else { throw CannotDraw(name: name) }
        return (picture, file)
    }

    struct CannotDraw: Error {
        let name: String
    }
}

/// Looks like the window that is being used. macOS does not bring a tool without an app bundle to the front.
private final class ActiveWindow: NSWindow {
    override var isKeyWindow: Bool { true }
    override var isMainWindow: Bool { true }

    /// Keeps its size on a screen that is too small for it, like the one of a build server.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

private extension EFIPartition {
    static let demoSSD = EFIPartition(id: EFIPartition.ssd.id, device: "disk0s1", driveName: "Internal SSD", connection: .internal, size: 209_715_200, isMounted: false)
    static let demoUSB = EFIPartition(id: EFIPartition.usb.id, device: "disk4s1", driveName: "USB Drive", connection: .usb, size: 209_715_200, isMounted: false)
}

private extension TestApp {
    /// Starts an action and leaves it running at this call.
    func pause(at call: String, _ action: @escaping @MainActor @Sendable () async -> Void) async {
        await mac.set { $0.pausePoint = call }
        Task { await action() }
        await mac.waitUntilPaused()
    }

    /// The EFI gets OpenCore 1.0.7 and a graphical boot menu, the folder everything for 1.0.9.
    func addUpgrade() async {
        func release(_ version: String, _ number: Int) -> ReleaseCatalog.Release {
            let drivers = [EFIPath("OpenRuntime.efi"): FileDigest("b\(number)"), EFIPath("OpenCanopy.efi"): FileDigest("c\(number)")]
            return .init(
                version: OpenCoreVersion(version)!, type: .release, openCore: FileDigest("a\(number)"), openRuntime: FileDigest("b\(number)"), drivers: drivers
            )
        }
        let releases = ReleaseCatalog([release("1.0.7", 7), release("1.0.9", 9)])
        await mac.set {
            $0.releases = releases
            $0.efi.merge(["OpenCore.efi": "a7", "Drivers/OpenRuntime.efi": "b7", "Drivers/OpenCanopy.efi": "c7", "Resources/Font/Font_1x.png": "1", "Resources/Font/Font_1x.bin": "1"]) { $1 }
            for name in [
                "Background", "Cursor", "Selected", "Selector", "SetDefault", "Left", "Right", "ShutDown", "Restart", "BtnFocus", "Password", "Dot", "Enter", "Lock", "HardDrive",
                "ExtHardDrive",
            ] {
                $0.efi["Resources/Image/Acidanthera/GoldenGate/\(name).icns"] = "1"
            }
            $0.folderFiles.merge([
                "OpenCore.efi": "a9", "Drivers/OpenRuntime.efi": "b9", "Drivers/OpenCanopy.efi": "c9", "Resources/Image/Acidanthera/GoldenGate/CapsLock.icns": "2",
                "Resources/Image/Acidanthera/GoldenGate/Background.icns": "2", "Resources/Image/Acidanthera/GoldenGate/Selector.icns": "2",
            ]) { $1 }
            $0.config = ConfigDeclarations(
                kexts: $0.config.kexts, acpi: $0.config.acpi, drivers: $0.config.drivers + [.init(path: EFIPath("OpenCanopy.efi"), isEnabled: true)],
                picker: .init(mode: "External", variant: "Default", uiScale: 1)
            )
        }
    }

    func goToUpgrade() async {
        await addUpgrade()
        await go(to: .edited)
        await model.chooseOpenCore(from: .folder)
    }

    /// An old driver stays on the EFI, one in the folder is no official one, a picture is missing, and so are some keys.
    func goToBlockedUpgrade() async {
        await addUpgrade()
        await mac.set {
            $0.folderFiles["Drivers/OpenRuntime.efi"] = "05"
            $0.folderFiles["Drivers/OpenCanopy.efi"] = nil
            $0.folderFiles["Resources/Image/Acidanthera/GoldenGate/CapsLock.icns"] = nil
            let drivers = $0.config.drivers.map { ConfigDeclarations.File(path: $0.path, isEnabled: true, lacksHideVerbose: true) }
            $0.config = ConfigDeclarations(kexts: $0.config.kexts, acpi: $0.config.acpi, drivers: drivers, picker: $0.config.picker)
            $0.findings = [.missingKey("HideVerbose", in: "Drivers"), .missingKey("SimpleTextInputEx", in: "AppleInput"), .missingKey("DeviceColors", in: "Generic")]
        }
        await go(to: .edited)
        await model.chooseOpenCore(from: .folder)
    }

    /// An EFI and a folder like the ones in the approved pictures.
    func fillWithDemoData() async {
        await mac.set {
            $0.connected = [.demoSSD, .demoUSB]
            $0.space = 84_000_000_000
            $0.saved = [
                Backup(id: "good", partition: EFIPartition.ssd.id, size: 209_715_200, digest: FileDigest("0123"), createdAt: Timestamp(secondsSince1970: 1_797_800_000), isKnownGood: true),
                Backup(id: "older", partition: EFIPartition.ssd.id, size: 209_715_200, digest: FileDigest("0123"), createdAt: Timestamp(secondsSince1970: 1_797_000_000), isKnownGood: false),
            ]
            let info = "Contents/Info.plist"
            $0.efi = [
                "OpenCore.efi": "a8", "config.plist": "1", "ACPI/SSDT-EC.aml": "1", "ACPI/SSDT-PLUG.aml": "1", "Drivers/OpenRuntime.efi": "b8", "Drivers/HfsPlus.efi": "1",
                "Kexts/Lilu.kext/\(info)": "1", "Kexts/OldDriver.kext/\(info)": "1", "Kexts/AppleALC.kext/\(info)": "1", "Kexts/VirtualSMC.kext/\(info)": "1",
            ]
            $0.folderFiles = [
                "config.plist": "2", "ACPI/SSDT-EC.aml": "2", "ACPI/SSDT-PLUG.aml": "1", "Drivers/OpenRuntime.efi": "b8", "Drivers/HfsPlus.efi": "1",
                "Kexts/Lilu.kext/\(info)": "2", "Kexts/NVMeFix.kext/\(info)": "1", "Kexts/VirtualSMC.kext/\(info)": "1",
            ]
            // The SSD writes no log file and has real serial numbers. The folder is like the USB drive, with samples.
            $0.configs = ["1": .init(rest: "1", values: .with(target: 3)), "2": .init(rest: "2", values: .with(target: 65, serials: .sample))]
            $0.config = ConfigDeclarations(
                kexts: ["Lilu", "VirtualSMC", "AppleALC", "NVMeFix"].map { .init(bundle: EFIPath("\($0).kext"), executable: nil, infoPlist: EFIPath(info), isEnabled: true) },
                acpi: ["SSDT-EC.aml", "SSDT-PLUG.aml"].map { .init(path: EFIPath($0), isEnabled: true) },
                drivers: ["OpenRuntime.efi", "HfsPlus.efi"].map { .init(path: EFIPath($0), isEnabled: true) }
            )
            func kext(_ name: String) -> EFIPath { EFIPath("Kexts/\(name).kext") }
            $0.versionsOnEFI = [kext("Lilu"): "1.7.0", kext("OldDriver"): "2.1.0", kext("AppleALC"): "1.9.4", kext("VirtualSMC"): "1.3.6"]
            $0.versionsInFolder = [kext("Lilu"): "1.7.1", kext("NVMeFix"): "1.1.3", kext("VirtualSMC"): "1.3.6"]
        }
    }
}
