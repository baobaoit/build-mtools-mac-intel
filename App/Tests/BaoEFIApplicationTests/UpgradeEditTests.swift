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

    func run(_ choice: OpenCoreChoice = .keep) async throws -> (EditSession, PreparedEdit) {
        let (session, edit) = try await PrepareEdit(folders: mac, images: mac, configs: mac, releases: mac, validator: mac)(
            EditSession(partition: .ssd, backup: .sample()), folder: FolderPath("/f"), openCore: build, openCoreChoice: choice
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

    @Test("Files that only look like drivers of OpenCore, on each side")
    func unofficial() async throws {
        await mac.set { $0.efi["Drivers/OpenCanopy.efi"] = "ff"; $0.folderFiles["Drivers/OpenRuntime.efi"] = "ff"; $0.folderFiles["Drivers/HfsPlus.efi"] = "ff" }
        let (_, edit) = try await setup.run()
        #expect(edit.unofficialOnEFI == [canopy])
        #expect(edit.unofficialInFolder == [runtime])
        #expect(edit.versionsOnEFI == [runtime: "1.0.8"])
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

@Suite("T10.12 Preparing an upgrade")
struct UpgradeEditTests {
    private static let font = "Resources/Font/Font_1x.png"
    private let upgrade = OpenCoreChoice.useFolder(FileDigest("a9")), new = OpenCoreBuild(version: v109, type: .release)
    let setup: UpgradeSetup
    var mac: FakeMac { setup.mac }

    /// A folder with everything that OpenCore 1.0.9 needs.
    init() async {
        setup = await UpgradeSetup()
        await mac.set { $0.folderFiles.merge(["OpenCore.efi": "a9", "Drivers/OpenCanopy.efi": "c9"]) { $1 } }
    }

    private func isBlocked(_ session: EditSession) -> Bool {
        do { _ = try session.writeRequest(connected: setup.connected); return false } catch { return error == .checksFailed }
    }

    @Test("When everything fits, it can be written")
    func success() async throws {
        let (session, edit) = try await setup.run(upgrade)
        #expect(edit.report.problems.isEmpty && edit.report.notRun.isEmpty)
        #expect(edit.warnings.isEmpty)
        #expect(edit.plan.toWrite.map(\.path) == [openCoreFile, EFIPath("config.plist"), canopy, EFIPath("Kexts/Lilu.kext")])
        #expect(edit.openCore.choice == upgrade)
        #expect([edit.openCore.onEFI, edit.openCore.afterWrite] == [setup.build, new])
        #expect(!edit.openCore.canUpgrade)
        #expect(edit.openCore.validatorFailure == nil)
        #expect(try session.writeRequest(connected: setup.connected).image == FileDigest("4567"))
    }

    @Test("ocvalidate of the new version is downloaded once, and checks the image that will be written")
    func validator() async throws {
        _ = try await setup.run(upgrade)
        #expect(await mac.calls.filter { $0.contains("ocvalidate") } == ["download ocvalidate 1.0.9", "ocvalidate 1.0.9 on working copy"])
        await mac.clearCalls()
        _ = try await setup.run(upgrade)
        #expect(await mac.calls.filter { $0.contains("ocvalidate") } == ["ocvalidate 1.0.9 on working copy"])
    }

    @Test("Without the new ocvalidate nothing can be written, and the old one does not stand in for it", arguments: [DownloadFailure.offline, .tooSlow, .wrongVersion])
    func offline(failure: DownloadFailure) async throws {
        await mac.set { $0.downloadFailure = failure; $0.fileSystemMessage = "Bad FAT" }
        let (session, edit) = try await setup.run(upgrade)
        #expect(edit.report.notRun == [.ocvalidate])
        #expect(edit.report.problems == [.fileSystemDamaged(details: "Bad FAT")], "the other checks still run")
        #expect(edit.openCore.validatorFailure == failure)
        #expect(await !mac.calls.contains { $0.hasPrefix("ocvalidate") })
        #expect(isBlocked(session))

        await mac.set { $0.downloadFailure = nil; $0.fileSystemMessage = nil }
        let (again, second) = try await setup.run(upgrade)
        #expect(second.report.passed)
        #expect(second.openCore.validatorFailure == nil)
        #expect(throws: Never.self) { try again.writeRequest(connected: setup.connected) }
    }

    @Test("What ocvalidate finds is about the new version")
    func findings() async throws {
        await mac.set { $0.findings = [.missingKey("NVRAM", in: "root")] }
        let (session, edit) = try await setup.run(upgrade)
        #expect(edit.report.problems == [.missingSections([ConfigSection("NVRAM")], needed: v109)])
        #expect(isBlocked(session))
    }

    @Test("An old driver that stays on the EFI blocks, also if the folder does not have one")
    func oldDriver() async throws {
        await mac.set { $0.folderFiles["Drivers/OpenCanopy.efi"] = nil; $0.efi["Drivers/OpenCanopy.efi"] = "c7" }
        let (session, edit) = try await setup.run(upgrade)
        #expect(edit.report.problems == [.bundledDriverMismatch(canopy, found: v107, needed: v109)])
        #expect(isBlocked(session))
    }

    @Test("OpenCore.efi that changed after the folder was read is not accepted", arguments: ["a8", "ff", nil])
    func changedMeanwhile(digest: String?) async throws {
        await mac.set {
            var files = $0.efi.merging($0.folderFiles) { $1 }
            files["OpenCore.efi"] = digest
            $0.sabotage = files
        }
        let (session, edit) = try await setup.run(upgrade)
        #expect(edit.report.problems(of: .matchesFolder) == [.copyMismatch(openCoreFile)])
        #expect(isBlocked(session))
    }

    @Test("The boot menu gets what it lacks from the folder, and blocks if that is not enough")
    func bootMenu() async throws {
        let icons = ["Cursor", "Selected", "Selector", "SetDefault", "Left", "Right", "ShutDown", "Restart", "BtnFocus", "Password", "Dot", "Enter", "Lock", "HardDrive", "ExtHardDrive"]
        let set = "Resources/Image/Acidanthera/GoldenGate/", capsLock = EFIPath(set + "CapsLock.icns")
        await mac.set {
            $0.config = ConfigDeclarations(kexts: [lilu], drivers: [driver("OpenRuntime.efi"), driver("OpenCanopy.efi")], picker: .init(mode: "External", variant: "Default", uiScale: 1))
            for name in icons { $0.efi["\(set)\(name).icns"] = "1" }
            $0.efi["Resources/Font/Font_1x.bin"] = "1"
            $0.folderFiles[Self.font] = "2"
        }
        let (session, edit) = try await setup.run(upgrade)
        #expect(edit.plan.changes.contains(.init(path: EFIPath(Self.font), action: .add)))
        #expect(edit.report.problems == [.missingBootMenuFile(capsLock, needed: v109)])
        #expect(edit.report.problems(of: .bootMenuFiles).count == 1)
        #expect(isBlocked(session))
        #expect(try await setup.run().1.report.passed, "without an upgrade it does not matter")

        await mac.set { $0.folderFiles["\(set)CapsLock.icns"] = "2"; $0.config = ConfigDeclarations(kexts: [lilu], drivers: $0.config.drivers, picker: .init(mode: "External", variant: "Default")) }
        let (second, better) = try await setup.run(upgrade)
        #expect(better.report.passed)
        #expect(better.warnings == [.mayNeedBootMenuFiles(["bin", "png"].map { EFIPath("Resources/Font/Font_2x.\($0)") }, openCore: v109)])
        #expect(throws: Never.self) { try second.writeRequest(connected: setup.connected) }
    }

    @Test("DEBUG instead of RELEASE: no download, and drivers of the other kind are a warning")
    func otherBuild() async throws {
        await mac.set { $0.folderFiles["OpenCore.efi"] = "d8"; $0.folderFiles["Drivers/OpenCanopy.efi"] = "c8" }
        let (_, edit) = try await setup.run(.useFolder(FileDigest("d8")))
        let debug = OpenCoreBuild(version: v108, type: .debug)
        #expect(edit.openCore.afterWrite == debug)
        #expect(edit.report.passed)
        #expect(edit.warnings.contains(.bundledDriverOfOtherBuild(canopy, openCore: debug)))
        #expect(await mac.calls.filter { $0.contains("ocvalidate") } == ["ocvalidate 1.0.8 on working copy"])
    }

    @Test("A choice that no longer fits counts as Keep", arguments: ["a8", "a7", "ff", "d8", nil])
    func noLongerValid(digest: String?) async throws {
        await mac.set { $0.folderFiles["OpenCore.efi"] = digest; $0.folderFiles["Drivers/OpenCanopy.efi"] = nil }
        let (_, edit) = try await setup.run(upgrade)
        #expect(edit.openCore.choice == .keep)
        #expect(edit.openCore.afterWrite == setup.build)
        #expect(!edit.plan.changes.contains { $0.path == openCoreFile })
        #expect(edit.report.passed)
        #expect(await mac.calls.filter { $0.contains("ocvalidate") } == ["ocvalidate 1.0.8 on working copy"])
    }

    @Test("When the EFI is full, nothing is downloaded")
    func full() async throws {
        await mac.set { $0.applyFailure = .full(needed: 3, available: 1) }
        let (session, edit) = try await setup.run(upgrade)
        #expect(edit.report.problems == [.notEnoughSpace(needed: 3, available: 1)])
        #expect(edit.openCore.validatorFailure == nil)
        #expect(await !mac.calls.contains("download ocvalidate 1.0.9"))
        #expect(isBlocked(session))
    }
}

@Suite("T10.13 Looking for new releases while editing")
struct LookForReleasesTests {
    let setup: UpgradeSetup
    var mac: FakeMac { setup.mac }
    var look: LookForReleases { LookForReleases(releases: mac) }
    private let v110 = OpenCoreVersion("1.1.0")!

    /// The folder has a release that the app does not know yet.
    init() async {
        setup = await UpgradeSetup()
        await mac.set { $0.folderFiles["OpenCore.efi"] = "b0" }
    }

    @Test("A release that is found can be chosen after the folder is read again")
    func found() async throws {
        await mac.set { [v110] in $0.newReleases = [release(v110, "b0", canopy: "c0"), release(v110, "b1", canopy: "c1", .debug)] }
        #expect(try await setup.run().1.openCore.offer == .notRecognized)
        #expect(await look() == .found([v110]))
        let edit = try await setup.run().1
        #expect(edit.openCore.offer == .upgrade(OpenCoreBuild(version: v110, type: .release)))
        #expect(edit.openCore.choice == .keep)
    }

    @Test("Nothing new")
    func nothingNew() async throws {
        #expect(await look() == .nothingNew)
        #expect(await mac.calls == ["look for new releases"])
    }

    @Test("Without a network it is not the same as nothing new", arguments: [DownloadFailure.offline, .other("error 500")])
    func failed(failure: DownloadFailure) async throws {
        await mac.set { $0.downloadFailure = failure }
        #expect(await look() == .failed(failure))
    }

    @Test("The open edit stays as it is, and can still be written")
    func session() async throws {
        await mac.set { [v110] in $0.newReleases = [release(v110, "b0", canopy: "c0")] }
        let (session, _) = try await setup.run()
        let request = try session.writeRequest(connected: setup.connected)
        await mac.clearCalls()
        _ = await look()
        #expect(await mac.calls == ["look for new releases"], "neither the folder nor the working copy is touched")
        #expect(try session.writeRequest(connected: setup.connected) == request)
    }
}
