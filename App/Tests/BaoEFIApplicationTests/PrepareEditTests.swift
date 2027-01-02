import BaoEFIApplication
import BaoEFIDomain
@testable import BaoEFITestSupport
import Testing

@Suite("T2.5 Prepare edit")
struct PrepareEditTests {
    let mac = FakeMac()
    let folder = FolderPath("/Users/me/EFI")
    let build = OpenCoreBuild(version: OpenCoreVersion("1.0.8")!, type: .release)
    let connected = PartitionList([.ssd])
    var prepare: PrepareEdit { PrepareEdit(folders: mac, images: mac, configs: mac, releases: mac, validator: mac) }

    /// An EFI with an old Lilu, and a folder with a new one. Everything is fine.
    init() async {
        await mac.set {
            $0.efi = ["OpenCore.efi": "a8", "config.plist": "1", "Kexts/Lilu.kext/Contents/Info.plist": "1"]
            $0.folderFiles = ["config.plist": "2", "Kexts/Lilu.kext/Contents/Info.plist": "2"]
            $0.config = ConfigDeclarations(kexts: [lilu])
        }
    }

    private func run() async throws -> (EditSession, PreparedEdit) {
        let (session, edit) = try await prepare(EditSession(partition: .ssd, backup: .sample()), folder: folder, openCore: build)
        return (session, try edit.get())
    }

    @Test("When all checks pass, the session can write the image that was checked")
    func success() async throws {
        let (session, edit) = try await run()
        #expect(edit.report.problems.isEmpty)
        #expect(edit.report.notRun.isEmpty)
        #expect(edit.plan.toWrite.map(\.path) == [EFIPath("config.plist"), EFIPath("Kexts/Lilu.kext")])
        #expect(try session.writeRequest(connected: connected).image == FileDigest("4567"))
    }

    @Test("Checks look at the image, not at the folder")
    func onImage() async throws {
        _ = try await run()
        #expect(await mac.calls == ["read folder", "fresh working copy", "apply [\"config.plist\", \"Lilu.kext\"]", "check files of working copy", "check file system", "ocvalidate 1.0.8 on working copy"])
    }

    @Test("Every reload starts from a fresh copy and gives the same result")
    func reload() async throws {
        let (session, first) = try await run()
        let (_, second) = try await prepare(session, folder: folder, openCore: build)
        #expect(try second.get() == first)
        #expect(await mac.calls.filter { $0 == "fresh working copy" }.count == 2)
    }

    struct Case: Sendable, CustomTestStringConvertible {
        let check: Check
        let problem: Problem
        let setUp: @Sendable (isolated FakeMac) -> Void
        var testDescription: String { problem.title }
    }

    static let cases = [
        Case(check: .fileSystem, problem: .fileSystemDamaged(details: "Bad FAT")) { $0.fileSystemMessage = "Bad FAT" },
        Case(check: .matchesFolder, problem: .copyMismatch(EFIPath("config.plist"))) { $0.sabotage = $0.efi },
        Case(check: .undamagedFiles, problem: .damagedFile(EFIPath("Kexts/Lilu.kext/a"))) { $0.damaged = [EFIPath("Kexts/Lilu.kext/a")] },
        Case(check: .undamagedFiles, problem: .emptyFile(EFIPath("config.plist"))) { $0.folderFiles["config.plist"] = FileDigest.emptyFile.description },
        Case(check: .declaredFiles, problem: .missingFile(EFIPath("Tools/T.efi"))) {
            $0.config = ConfigDeclarations(kexts: [lilu], tools: [.init(path: EFIPath("T.efi"), isEnabled: true)])
        },
        Case(check: .declaredFiles, problem: .undeclaredKext(EFIPath("Kexts/Lilu.kext"))) { $0.config = ConfigDeclarations() },
        Case(check: .bundledDrivers, problem: .openRuntimeMismatch(EFIPath("Drivers/OpenRuntime.efi"), found: nil, needed: OpenCoreVersion("1.0.8")!)) {
            $0.efi["Drivers/OpenRuntime.efi"] = "b9"
            $0.config = ConfigDeclarations(kexts: [lilu], drivers: [.init(path: EFIPath("OpenRuntime.efi"), isEnabled: true)])
        },
        Case(check: .vault, problem: .vaultEnabled) { $0.config = ConfigDeclarations(kexts: [lilu], usesVault: true) },
        Case(check: .ocvalidate, problem: .ocvalidate("Bad key")) { $0.messages = ["Bad key"] },
        // Names the driver that the config.plist of the folder declares.
        Case(check: .ocvalidate, problem: .missingKeys([
            .init(name: "HideVerbose", places: [ConfigSection("UEFI", "Drivers")], defaultValue: "<false/>", drivers: [EFIPath("OpenRuntime.efi")]),
        ], needed: OpenCoreVersion("1.0.8")!)) {
            $0.config = ConfigDeclarations(kexts: [lilu], drivers: [.init(path: EFIPath("OpenRuntime.efi"), isEnabled: true, lacksHideVerbose: true)])
            $0.findings = [.missingKey("HideVerbose", in: "Drivers")]
        },
        Case(check: .ocvalidate, problem: .missingSections([ConfigSection("NVRAM")], needed: OpenCoreVersion("1.0.8")!)) { $0.findings = [.missingKey("NVRAM", in: "root")] },
        Case(check: .ocvalidate, problem: .unusedKeys([.init(name: "DeviceColors", places: [ConfigSection("PlatformInfo", "Generic")])], openCore: OpenCoreVersion("1.0.8")!)) {
            $0.findings = [.unusedKey("DeviceColors", in: "Generic")]
        },
    ]

    @Test("Each kind of problem blocks writing", arguments: cases)
    func problems(sample: Case) async throws {
        await mac.set(sample.setUp)
        let (session, edit) = try await run()
        #expect(edit.report.problems(of: sample.check).contains(sample.problem))
        #expect(throws: WriteRefusal.checksFailed) { try session.writeRequest(connected: connected) }
    }

    @Test("An unused empty file on the EFI is shown, but does not block")
    func unusedEmptyFile() async throws {
        await mac.set { $0.efi["ACPI/SSDT-OLD.aml"] = FileDigest.emptyFile.description }
        let (session, edit) = try await run()
        #expect(edit.unusedBrokenFiles == [EFIPath("ACPI/SSDT-OLD.aml")])
        #expect(edit.report.passed)
        #expect(throws: Never.self) { try session.writeRequest(connected: connected) }
    }

    @Test("The same goes for an unused file that was cut off, but not for one that is used")
    func unusedDamagedFile() async throws {
        let old = EFIPath("Drivers/Old.efi"), runtime = EFIPath("Drivers/OpenRuntime.efi")
        await mac.set { $0.damaged = [old] }
        let (session, edit) = try await run()
        #expect(edit.unusedBrokenFiles == [old])
        #expect(edit.report.passed)
        #expect(throws: Never.self) { try session.writeRequest(connected: connected) }

        await mac.set {
            $0.config = ConfigDeclarations(kexts: [lilu], drivers: [.init(path: EFIPath("OpenRuntime.efi"), isEnabled: false)])
            $0.damaged = [old, runtime]
        }
        let second = try await run().1
        #expect(second.unusedBrokenFiles == [old])
        #expect(second.report.problems(of: .undamagedFiles) == [.damagedFile(runtime)])
    }

    @Test("Shows the version of each kext on the EFI and in the folder")
    func versions() async throws {
        let path = EFIPath("Kexts/Lilu.kext")
        await mac.set { $0.versionsOnEFI = [path: "1.7.0"]; $0.versionsInFolder = [path: "1.7.1"] }
        let edit = try await run().1
        #expect(edit.versionsOnEFI == [path: "1.7.0"])
        #expect(edit.versionsInFolder == [path: "1.7.1"])
    }

    @Test("A missing kext is reported once")
    func noDuplicates() async throws {
        await mac.set { $0.config = ConfigDeclarations(kexts: [lilu, needed]) }
        #expect(try await run().1.report.problems == [.missingFile(EFIPath("Kexts/Needed.kext"))])
    }

    @Test("A full EFI is reported, and the checks that could not run count as failed")
    func full() async throws {
        await mac.set { $0.applyFailure = .full(needed: 3, available: 1) }
        let (session, edit) = try await run()
        #expect(edit.report.problems == [.notEnoughSpace(needed: 3, available: 1)])
        #expect(edit.report.notRun.contains(.ocvalidate))
        #expect(throws: WriteRefusal.checksFailed) { try session.writeRequest(connected: connected) }
    }

    @Test("If ocvalidate cannot run, writing stays blocked")
    func validatorFails() async throws {
        await mac.set { $0.validatorFails = true }
        let (session, edit) = try await run()
        #expect(edit.report.notRun == [.ocvalidate])
        #expect(throws: WriteRefusal.checksFailed) { try session.writeRequest(connected: connected) }
    }

    @Test("A folder that cannot be read is an error and changes nothing")
    func unreadable() async throws {
        await mac.set { $0.unreadableFolder = UnreadableFolder(.noConfigPlist) }
        await #expect(throws: UnreadableFolder(.noConfigPlist)) { try await run() }
        #expect(await mac.calls == ["read folder"])
    }

    @Test("When a reload fails, the earlier result can no longer be written", arguments: [true, false])
    func failedReload(folderFails: Bool) async throws {
        let (checked, _) = try await run()
        await mac.set { if folderFails { $0.unreadableFolder = UnreadableFolder(.noConfigPlist) } else { $0.efiUnreadable = true } }
        let (session, edit) = try await prepare(checked, folder: folder, openCore: build)
        #expect(throws: (any Error).self) { try edit.get() }
        #expect(throws: WriteRefusal.notChecked) { try session.writeRequest(connected: connected) }
    }

    @Test("Nothing to change means nothing to write")
    func noChanges() async throws {
        await mac.set { $0.folderFiles = ["config.plist": "1"] }
        let (session, edit) = try await run()
        #expect(edit.plan.state == .noChanges)
        #expect(throws: WriteRefusal.noChanges) { try session.writeRequest(connected: connected) }
    }
}

private let lilu = ConfigDeclarations.Kext(bundle: EFIPath("Lilu.kext"), executable: nil, infoPlist: EFIPath("Contents/Info.plist"), isEnabled: true)
private let needed = ConfigDeclarations.Kext(bundle: EFIPath("Needed.kext"), executable: nil, infoPlist: EFIPath("Contents/Info.plist"), isEnabled: true)
