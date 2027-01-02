import BaoEFIApplication
import BaoEFIDomain
@testable import BaoEFITestSupport
import Testing

private let configPath = EFIPath("config.plist")

@Suite("T6.2 Prepare the config.plist of a drive")
struct PrepareDriveSettingsTests {
    let mac = FakeMac()
    let folder = FolderPath("/Users/me/EFI")
    let build = OpenCoreBuild(version: OpenCoreVersion("1.0.8")!, type: .release)
    var prepare: PrepareEdit { PrepareEdit(folders: mac, images: mac, configs: mac, releases: mac, validator: mac) }

    /// An EFI and a folder that differ in config.plist only: on the EFI it is "1", in the folder "2".
    init() async {
        await mac.set {
            $0.efi = ["OpenCore.efi": "a8", "config.plist": "1"]
            $0.folderFiles = ["config.plist": "2"]
        }
        await configs(efi: .with(target: 3), folder: .with(target: 65, serials: .sample))
    }

    private func configs(efi: DriveValues, folder: DriveValues, sameRest: Bool = false) async {
        await mac.set { $0.configs = ["1": .init(rest: "a", values: efi), "2": .init(rest: sameRest ? "a" : "b", values: folder)] }
    }

    private func run(on partition: EFIPartition = .ssd, _ choices: DriveChoices = DriveChoices()) async throws -> (EditSession, PreparedEdit) {
        let (session, edit) = try await prepare(EditSession(partition: partition, backup: .sample(of: partition)), folder: folder, openCore: build, choices: choices)
        return (session, try edit.get())
    }

    @Test("SSD: the copy gets the folder's config.plist with the settings of the SSD (AT-01)")
    func ssd() async throws {
        let (session, edit) = try await run()
        #expect(edit.report.passed)
        #expect(edit.settings.result(of: .target) == .keep)
        #expect(edit.plan.toWrite == [.init(path: configPath, action: .replace)])
        #expect(await mac.configOnCopy == .init(rest: "b", values: .with(target: 3)))
        #expect(throws: Never.self) { try session.writeRequest(connected: PartitionList([.ssd])) }
    }

    @Test("USB: Target comes from the folder (AT-02)")
    func usb() async throws {
        let (session, edit) = try await run(on: .usb)
        #expect(edit.report.passed)
        #expect(await mac.configOnCopy == .init(rest: "b", values: .with(target: 65)))
        #expect(throws: Never.self) { try session.writeRequest(connected: PartitionList([.usb])) }
    }

    @Test("If only settings of the drive differ, there is nothing to write (AT-03)")
    func onlySettingsDiffer() async throws {
        await configs(efi: .with(target: 3), folder: .with(target: 65, serials: .sample), sameRest: true)
        let (session, edit) = try await run()
        #expect(edit.plan.changes.first == .init(path: configPath, action: .unchanged))
        #expect(edit.report.passed)
        #expect(throws: WriteRefusal.noChanges) { try session.writeRequest(connected: PartitionList([.ssd])) }
    }

    @Test("SSD whose Target is not 3 gets 3 (AT-15, AT-16)", arguments: [65, 0])
    func setTo3(folderTarget: Int) async throws {
        await configs(efi: .with(target: 65), folder: .with(target: folderTarget), sameRest: true)
        let edit = try await run().1
        #expect(edit.report.passed)
        #expect(await mac.configOnCopy == .init(rest: "a", values: .with(target: 3)))
    }

    @Test("Sample serial numbers on both sides are never written (AT-07)")
    func samples() async throws {
        await configs(efi: .with(serials: .sample), folder: .with(serials: .sample))
        let (session, edit) = try await run()
        #expect(edit.report.problems == [.noRealSerials(onEFI: [.mlb, .rom, .serialNumber, .uuid], inFolder: [.mlb, .rom, .serialNumber, .uuid])])
        #expect(throws: WriteRefusal.checksFailed) { try session.writeRequest(connected: PartitionList([.ssd])) }
    }

    @Test("What the person chooses is what the copy gets (AT-11)")
    func choice() async throws {
        await configs(efi: .with(target: 3, serials: .sample), folder: .with(target: 65))
        let (session, edit) = try await run()
        #expect(edit.report.problems == [.unusableSerialsOnEFI([.mlb, .rom, .serialNumber, .uuid])])
        #expect(throws: WriteRefusal.checksFailed) { try session.writeRequest(connected: PartitionList([.ssd])) }
        var choices = DriveChoices()
        choices.choose(.folder, for: .serials, in: edit.settings.inFolder)
        let after = try await run(choices).1
        #expect(after.report.passed)
        #expect(await mac.configOnCopy == .init(rest: "b", values: .with(target: 3)))
    }

    @Test("An EFI without config.plist: Target is still 3, the rest has to be chosen (AT-14)")
    func noConfigOnEFI() async throws {
        await configs(efi: .usual, folder: .with(target: 65, applePanic: false))
        await mac.set { $0.efi["config.plist"] = nil }
        let edit = try await run().1
        #expect(edit.settings.onEFI == .unreadable)
        #expect(edit.report.problems == [.unreadableOnEFI([.applePanic, .serials])])
        #expect(await mac.configOnCopy == .init(rest: "b", values: .with(target: 3, applePanic: false)))
    }

    @Test("A setting that is missing in the folder is never added or guessed (AT-32)")
    func missing() async throws {
        let unclear = DriveValues.with(target: nil, unclear: [.target])
        await configs(efi: .with(target: 3), folder: unclear)
        let (session, edit) = try await run()
        #expect(edit.report.problems == [.unclearSettings([.target])])
        #expect(await mac.configOnCopy == .init(rest: "b", values: unclear), "the copy has the config.plist of the folder")
        #expect(throws: WriteRefusal.checksFailed) { try session.writeRequest(connected: PartitionList([.ssd])) }
    }

    @Test("A folder that is not clear is not adapted at all, and only that is reported")
    func missingAmongOthers() async throws {
        let unclear = DriveValues.with(target: 65, applePanic: nil, serials: .sample, unclear: [.applePanic])
        await configs(efi: .with(target: 3), folder: unclear)
        let edit = try await run().1
        #expect(edit.report.problems == [.unclearSettings([.applePanic])])
        #expect(await mac.configOnCopy == .init(rest: "b", values: unclear))
    }

    @Test("The checks read config.plist from the image again (AT-24, AT-38)")
    func secondCheck() async throws {
        await configs(efi: .with(target: 3), folder: .with(target: 65))
        await mac.set { $0.configs["bad"] = .init(rest: "b", values: .with(target: 65)); $0.configOnImage = FileDigest("bad") }
        let target = try await run().1
        #expect(target.report.problems(of: .logSetting) == [.targetIsNot3])
        #expect(target.report.problems(of: .matchesFolder) == [.copyMismatch(configPath)])
        await mac.set { $0.configs["bad"] = .init(rest: "b", values: .with(target: 3, serials: .sample)) }
        #expect(try await run().1.report.problems(of: .serials) == [.sampleSerials([.mlb, .rom, .serialNumber, .uuid])])
        await mac.set { $0.configs["bad"] = .init(rest: "b", values: .with(target: 3, applePanic: false)) }
        #expect(try await run().1.report.problems == [.copyMismatch(configPath)], "not what the person has seen")
    }

    @Test("Nothing but the settings of the drive may differ from the folder (AT-38)")
    func careless() async throws {
        await mac.set { $0.editorIsCareless = true }
        #expect(try await run().1.report.problems == [.copyMismatch(configPath)])
    }

    @Test("If config.plist cannot be adapted, nothing is prepared")
    func editingFails() async throws {
        await mac.set { $0.editingFails = true }
        let (session, edit) = try await prepare(EditSession(partition: .ssd, backup: .sample()), folder: folder, openCore: build)
        #expect(throws: FakeMac.Failure()) { try edit.get() }
        #expect(throws: WriteRefusal.notChecked) { try session.writeRequest(connected: PartitionList([.ssd])) }
    }

    @Test("ocvalidate about a value that came from the EFI (AT-18)")
    func validator() async throws {
        let message = "PlatformInfo->Generic->MLB is borked!"
        await mac.set { $0.messages = [message, "Bad key"] }
        #expect(try await run().1.report.problems(of: .ocvalidate) == [.ocvalidateOnKept(message, .serials), .ocvalidate("Bad key")])
        await mac.set { $0.findings = [.missingKey("Foo", in: "Output")] }
        #expect(try await run().1.report.problems(of: .ocvalidate) == [
            .missingKeys([.init(name: "Foo", places: [ConfigSection("UEFI", "Output")])], needed: OpenCoreVersion("1.0.8")!),
            .ocvalidateOnKept(message, .serials), .ocvalidate("Bad key"),
        ])
    }

    @Test("A drive that is connected in another way since the copy is not written to (AT-33)")
    func connectedDifferently() async throws {
        let (session, _) = try await run(on: .usb)
        await mac.set { $0.connected[1].connection = .other; $0.clearCalls() }
        await #expect(throws: WriteRefusal.connectedDifferently) { try await WriteEFI(partitions: mac, device: mac, backups: mac, images: mac)(session) }
        #expect(await mac.calls.isEmpty)
    }
}

@Suite("T6.3 Target of a backup")
struct RestoreTargetTests {
    let mac = FakeMac()
    var restore: RestoreBackup { RestoreBackup(partitions: mac, device: mac, backups: mac, images: mac, configs: mac, time: mac) }

    /// A backup in which OpenCore writes log files.
    init() async {
        await mac.set {
            $0.efi = ["config.plist": "2", "a": "1"]
            $0.backupFiles = ["old": ["config.plist": "65", "a": "1"], "usb": ["config.plist": "65"]]
            $0.configs = ["65": .init(rest: "old", values: .with(target: 65)), "2": .init(rest: "new", values: .with(target: 3))]
        }
    }

    private var wroteNothing: Bool { get async { await !mac.calls.contains { $0.hasPrefix("write") || $0 == "remember write" } } }

    @Test("EFI/OC goes back to an SSD as it was, except that Target is 3 (AT-22)")
    func ssd() async throws {
        #expect(try await restore.check(.sample()) == .openCore(.setTo3(from: 65)))
        #expect(await mac.calls.isEmpty)
        await mac.set { $0.keepsWorkingCopy = true }
        let result = try await restore(.sample(), .openCore(.setTo3(from: 65)))
        #expect(result.outcome == .restored)
        #expect(result.write.setsTarget)
        #expect(await mac.configOnCopy == .init(rest: "old", values: .with(target: 3)))
        #expect(try await mac.contents(of: .workingCopy(.sample()))[EFIPath("a")] == FileDigest("1"))
    }

    @Test("On USB, and when it is 3 already, the backup goes back as it is (AT-28)")
    func asInBackup() async throws {
        let usb = Backup.sample(of: .usb, id: "usb")
        #expect(try await restore.check(usb) == .openCore(.asInBackup))
        await mac.set { $0.keepsWorkingCopy = true }
        let result = try await restore(usb, .openCore(.asInBackup))
        #expect(!result.write.setsTarget)
        #expect(await mac.configOnCopy == .init(rest: "old", values: .with(target: 65)))
        await mac.set { $0.configs["65"]?.values = .with(target: 3) }
        #expect(try await restore.check(.sample()) == .openCore(.asInBackup))
        #expect(try await !restore(.sample(), .openCore(.asInBackup)).write.setsTarget)
    }

    @Test("If Target cannot be changed safely, the backup goes back as it is, and that is said before (AT-26)", arguments: [true, false])
    func cannotChange(isUnclear: Bool) async throws {
        await mac.set { if isUnclear { $0.configs["65"]?.values = .with(target: nil, unclear: [.target]) } else { $0.editingFails = true } }
        #expect(try await restore.check(.sample()) == .openCore(.cannotChange))
        await mac.set { $0.keepsWorkingCopy = true }
        let result = try await restore(.sample(), .openCore(.cannotChange))
        #expect(result.outcome == .restored)
        #expect(!result.write.setsTarget)
        #expect(try await mac.contents(of: .workingCopy(.sample())) == tree(["config.plist": "65", "a": "1"]))
    }

    @Test("An editor that changes more than Target is not trusted")
    func careless() async throws {
        await mac.set { $0.editorIsCareless = true }
        #expect(try await restore.check(.sample()) == .openCore(.cannotChange))
    }

    @Test("An editor that does not change Target although it says so is not trusted either")
    func lazy() async throws {
        await mac.set { $0.editorIsLazy = true }
        #expect(try await restore.check(.sample()) == .openCore(.cannotChange))
    }

    @Test("If config.plist cannot be read from the backup, that is said and nothing is written (AT-40)")
    func cannotRead() async throws {
        await mac.set { $0.configReadsFail = [true] }
        await #expect(throws: FakeMac.Failure.self) { try await restore.check(.sample()) }
        // The person has agreed to something. Then it cannot be read any more.
        for agreed in [RestoredTarget.setTo3(from: 65), .asInBackup] {
            await mac.set { $0.configReadsFail = [true] }
            await #expect(throws: FakeMac.Failure.self) { try await restore(.sample(), .openCore(agreed)) }
        }
        #expect(await mac.calls.isEmpty)
    }

    @Test("A backup without config.plist goes back as it is")
    func noConfig() async throws {
        await mac.set { $0.backupFiles = ["old": ["a": "2"]] }
        #expect(try await restore.check(.sample()) == .openCore(.asInBackup))
    }

    @Test("Sample serial numbers in a backup do not stop it: a drive that starts comes first (AT-29)")
    func samples() async throws {
        await mac.set { $0.configs["65"]?.values = .with(target: 65, serials: .sample) }
        #expect(try await restore(.sample(), .openCore(.setTo3(from: 65))).outcome == .restored)
    }

    @Test("Nothing is written if Target would end up in another way than the person has seen (AT-33)")
    func notAsAgreed() async throws {
        for agreed in [RestoredTarget.asInBackup, .cannotChange, .setTo3(from: 0)] {
            await #expect(throws: WriteRefusal.connectedDifferently) { try await restore(.sample(), .openCore(agreed)) }
        }
        #expect(await mac.calls.isEmpty)
    }

    @Test("Nothing to restore if only Target differs from the backup, and it is 3 already")
    func same() async throws {
        await mac.set { $0.configs["2"]?.rest = "old" }
        await #expect(throws: OpenCoreRestore.Refusal.alreadyTheSame) { try await restore(.sample(), .openCore(.setTo3(from: 65))) }
        #expect(await wroteNothing)
    }

    @Test("Setting Target is remembered with the write, also when the write fails or the app quits (AT-34)")
    func remembered() async throws {
        await mac.set { $0.outcome = .damaged }
        _ = try await restore(.sample(), .openCore(.setTo3(from: 65)))
        #expect(await mac.pending?.setsTarget == true)
        await mac.set { $0.statuses = [.finished(.written)]; $0.pending = PendingWrite(backup: .sample(), kind: .restoreOpenCore, setsTarget: true) }
        let resume = ResumeWrite(device: mac, backups: mac, time: mac)
        let result = try await resume(#require(try await resume.pending()))
        #expect(result.outcome == .restored)
        #expect(result.write.setsTarget)
    }

    @Test("A whole partition goes back exactly as it was, and then it says that Target is not 3 (AT-27, AT-39)")
    func wholePartition() async throws {
        #expect(await restore.unsuitedTarget(after: .sample()) == .init(value: 65, canBeSet: true))
        #expect(await mac.calls.allSatisfy { $0.hasPrefix("check ") })
        await mac.set { $0.configs["65"]?.values = .with(target: nil, unclear: [.target]) }
        #expect(await restore.unsuitedTarget(after: .sample()) == .init(value: nil, canBeSet: false))
    }

    @Test("Without an offer to set it if the backup itself is damaged or cannot be edited (AT-36)", arguments: ["damaged", "cannot be checked", "cannot be edited"])
    func damagedBackup(state: String) async throws {
        await mac.set {
            if state == "damaged" { $0.fileSystemMessage = "Bad FAT" }
            $0.cannotCheckFileSystem = state == "cannot be checked"
            $0.editingFails = state == "cannot be edited"
        }
        #expect(await restore.unsuitedTarget(after: .sample()) == .init(value: 65, canBeSet: false))
    }

    @Test("If it cannot be read after the whole partition was restored, that is said, too (AT-40)")
    func wholePartitionCannotRead() async throws {
        await mac.set { $0.configReadsFail = [true] }
        #expect(await restore.unsuitedTarget(after: .sample()) == .init(value: nil, canBeSet: false))
        await mac.set { $0.configReadsFail = [true] }
        #expect(await restore.unsuitedTarget(after: .sample(of: .usb, id: "usb")) == nil)
    }

    @Test("Nothing to say on USB, with 3, without config.plist, or without the drive")
    func suited() async throws {
        #expect(await restore.unsuitedTarget(after: .sample(of: .usb, id: "usb")) == nil)
        await mac.set { $0.connected = [] }
        #expect(await restore.unsuitedTarget(after: .sample()) == nil)
        await mac.set { $0.connected = [.ssd]; $0.configs["65"]?.values = .with(target: 3) }
        #expect(await restore.unsuitedTarget(after: .sample()) == nil)
        await mac.set { $0.backupFiles = ["old": ["a": "1"]] }
        #expect(await restore.unsuitedTarget(after: .sample()) == nil)
    }
}

@Suite("T6.2 The text of a config.plist")
struct ConfigFileTests {
    @Test("Is never shown, because it has the serial numbers in it (AT-21)")
    func hidden() {
        let file = ConfigFile(bytes: Array("C02TESTTEST1".utf8), digest: FileDigest("ab"))
        let folder = PreparedFolder(files: try! tree([:]), config: ConfigDeclarations(), configFile: file)
        var dumped = ""
        dump(folder, to: &dumped)
        for text in ["\(file)", String(reflecting: file), "\(folder)", dumped] {
            #expect(!text.contains("C02TEST"))
            #expect(!text.contains("67, 48, 50"), "nor as numbers")
        }
    }
}
