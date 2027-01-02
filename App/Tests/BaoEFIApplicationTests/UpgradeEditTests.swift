import BaoEFIApplication
import BaoEFIDomain
@testable import BaoEFITestSupport
import Testing

private let lilu = ConfigDeclarations.Kext(bundle: EFIPath("Lilu.kext"), executable: nil, infoPlist: EFIPath("Contents/Info.plist"), isEnabled: true)
private let openCoreFile = EFIPath("OpenCore.efi"), canopy = EFIPath("Drivers/OpenCanopy.efi"), runtime = EFIPath("Drivers/OpenRuntime.efi")
private let v107 = OpenCoreVersion("1.0.7")!, v108 = OpenCoreVersion("1.0.8")!, v109 = OpenCoreVersion("1.0.9")!
private func driver(_ name: String) -> ConfigDeclarations.File { .init(path: EFIPath(name), isEnabled: true) }

/// Digests are made up: "c7" is OpenCanopy.efi of 1.0.7. OpenRuntime.efi of 1.0.8 and 1.0.9 is the same file, as in reality.
private func release(_ version: OpenCoreVersion, _ openCore: String, canopy: String, _ type: OpenCoreBuild.BuildType = .release) -> ReleaseCatalog.Release {
    .init(version: version, type: type, openCore: FileDigest(openCore), openRuntime: FileDigest("r8"), drivers: [EFIPath("OpenRuntime.efi"): FileDigest("r8"), EFIPath("OpenCanopy.efi"): FileDigest(canopy)])
}

/// An EFI with OpenCore 1.0.8, where everything is fine.
struct UpgradeSetup {
    let mac = FakeMac()
    let build = OpenCoreBuild(version: v108, type: .release)
    let connected = PartitionList([.ssd])

    init() async {
        await mac.set {
            $0.releases = ReleaseCatalog([
                release(v107, "a7", canopy: "c7"), release(v108, "a8", canopy: "c8"), release(v108, "d8", canopy: "cd", .debug), release(v109, "a9", canopy: "c9"),
            ])
            $0.installed = [v108]
            $0.efi = ["OpenCore.efi": "a8", "config.plist": "1", "Kexts/Lilu.kext/Contents/Info.plist": "1", "Drivers/OpenRuntime.efi": "r8", "Drivers/OpenCanopy.efi": "c8"]
            $0.folderFiles = ["config.plist": "2", "Kexts/Lilu.kext/Contents/Info.plist": "2"]
            $0.config = ConfigDeclarations(kexts: [lilu], drivers: [driver("OpenRuntime.efi"), driver("OpenCanopy.efi")])
        }
    }

    func run() async throws -> (EditSession, PreparedEdit) {
        let (session, edit) = try await PrepareEdit(folders: mac, images: mac, configs: mac, releases: mac, validator: mac)(
            EditSession(partition: .ssd, backup: .sample()), folder: FolderPath("/f"), openCore: build
        )
        return (session, try edit.get())
    }
}

@Suite("T10.11 Preparing an edit that keeps OpenCore.efi")
struct KeepOpenCoreTests {
    let setup: UpgradeSetup
    var mac: FakeMac { setup.mac }
    init() async { setup = await UpgradeSetup() }

    @Test("Rule 8: with the same OpenCore.efi in the folder, or none, everything is as it was before")
    func rule8() async throws {
        let calls = [
            "read folder", "fresh working copy", "apply [\"config.plist\", \"Lilu.kext\"]", "check files of working copy", "check file system", "ocvalidate 1.0.8 on working copy",
        ]
        let (_, without) = try await setup.run()
        #expect(await mac.calls == calls)
        #expect(without.openCore.offer == .notInFolder)
        #expect(without.report.passed)

        await mac.set { $0.folderFiles["OpenCore.efi"] = "a8"; $0.folderFiles["Resources/Font/Font_1x.png"] = "1" }
        await mac.clearCalls()
        let (session, same) = try await setup.run()
        #expect(await mac.calls == calls)
        #expect(same.openCore.offer == .same)
        for openCore in [without.openCore, same.openCore] {
            #expect(openCore.choice == .keep)
            #expect([openCore.onEFI, openCore.afterWrite] == [setup.build, setup.build])
        }
        #expect(same.plan == without.plan)
        #expect(same.report == without.report)
        #expect(same.warnings.isEmpty && without.warnings.isEmpty)
        #expect(throws: Never.self) { try session.writeRequest(connected: setup.connected) }
    }

    @Test("Rule 7: a newer one in the folder is offered, but nobody has chosen it")
    func rule7() async throws {
        await mac.set { $0.folderFiles["OpenCore.efi"] = "a9"; $0.folderFiles["Resources/Font/Font_1x.png"] = "1" }
        let (session, edit) = try await setup.run()
        #expect(edit.openCore.offer == .upgrade(OpenCoreBuild(version: v109, type: .release)))
        #expect(edit.openCore.choice == .keep)
        #expect(edit.openCore.afterWrite == setup.build)
        #expect(edit.openCore.canUpgrade)
        #expect(!edit.plan.changes.contains { $0.path == openCoreFile || $0.path.isInside(EFIPath("Resources")) })
        #expect(edit.report.passed)
        #expect(await mac.calls.filter { $0.contains("ocvalidate") } == ["ocvalidate 1.0.8 on working copy"])
        #expect(throws: Never.self) { try session.writeRequest(connected: setup.connected) }
    }

    @Test("Why the one in the folder cannot be used", arguments: [
        ("a7", nil, nil, OpenCoreOffer.older(v107)), ("ff", nil, nil, .notRecognized), ("a9", .damaged, nil, .unusable(UnusableFile(openCoreFile, .damaged))),
        ("a9", nil, UnusableFile(EFIPath("Resources/Image/a"), .link), .unusable(UnusableFile(EFIPath("Resources/Image/a"), .link))),
    ] as [(String, UnusableFile.Reason?, UnusableFile?, OpenCoreOffer)])
    func offers(digest: String, unusable: UnusableFile.Reason?, resources: UnusableFile?, offer: OpenCoreOffer) async throws {
        await mac.set { $0.folderFiles["OpenCore.efi"] = digest; $0.unusableOpenCore = unusable; $0.resourcesProblem = resources }
        let (_, edit) = try await setup.run()
        #expect(edit.openCore.offer == offer)
        #expect(!edit.openCore.canUpgrade)
        #expect(edit.report.passed)
    }

    @Test("Versions of the drivers that come with OpenCore, next to those of the kexts")
    func versions() async throws {
        let kext = EFIPath("Kexts/Lilu.kext")
        await mac.set {
            $0.efi["Drivers/HfsPlus.efi"] = "h"
            $0.versionsOnEFI = [kext: "1.7.0"]; $0.versionsInFolder = [kext: "1.7.1"]
            $0.folderFiles.merge(["OpenCore.efi": "a9", "Drivers/OpenRuntime.efi": "r8", "Drivers/OpenCanopy.efi": "c7", "Drivers/HfsPlus.efi": "h"]) { $1 }
        }
        let (_, edit) = try await setup.run()
        #expect(edit.versionsOnEFI == [kext: "1.7.0", runtime: "1.0.8", canopy: "1.0.8"])
        #expect(edit.versionsInFolder == [kext: "1.7.1", runtime: "1.0.9", canopy: "1.0.7"])
    }

    /// Otherwise the same file would seem to have two versions.
    @Test("Without an OpenCore.efi in the folder, its drivers are compared with the one on the EFI", arguments: [nil, "ff"])
    func versionsWithoutOpenCore(digest: String?) async throws {
        await mac.set { $0.folderFiles["Drivers/OpenRuntime.efi"] = "r8"; $0.folderFiles["OpenCore.efi"] = digest }
        #expect(try await setup.run().1.versionsInFolder == [runtime: "1.0.8"])
    }

    @Test("Another driver of the wrong version is only a warning")
    func warning() async throws {
        await mac.set { $0.folderFiles["Drivers/OpenCanopy.efi"] = "c7" }
        let (session, edit) = try await setup.run()
        #expect(edit.warnings == [.bundledDriverMismatch(canopy, found: v107, openCore: v108)])
        #expect(edit.report.passed)
        #expect(throws: Never.self) { try session.writeRequest(connected: setup.connected) }
    }
}
