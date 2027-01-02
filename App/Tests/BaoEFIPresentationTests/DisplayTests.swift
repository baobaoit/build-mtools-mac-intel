import BaoEFIApplication
import BaoEFIDomain
@testable import BaoEFIPresentation
@testable import BaoEFITestSupport
import Testing

@MainActor
@Suite("T4.4 What the Edit screen lists")
struct ChangeListTests {
    let app: TestApp

    init() async {
        app = await TestApp()
    }

    private func list() async -> ChangeList? {
        await app.go(to: .edited)
        guard case .editing(let editing) = app.model.screen, let edit = editing.edit else { return nil }
        return ChangeList(edit)
    }

    @Test("Each kind of change has its label, with the versions of kexts")
    func labels() async throws {
        await app.mac.set {
            $0.efi = [
                "OpenCore.efi": "a8", "config.plist": "1", "ACPI/A.aml": "1", "Drivers/D.efi": "1",
                "Kexts/Keep.kext/Contents/Info.plist": "1", "Kexts/Old.kext/Contents/Info.plist": "1", "Kexts/Same.kext/Contents/Info.plist": "1", "Kexts/Up.kext/Contents/Info.plist": "1",
            ]
            $0.folderFiles = ["config.plist": "2", "ACPI/A.aml": "2", "Drivers/D.efi": "1", "Kexts/New.kext/Contents/Info.plist": "1", "Kexts/Same.kext/Contents/Info.plist": "1", "Kexts/Up.kext/Contents/Info.plist": "2"]
            $0.config = ConfigDeclarations(
                kexts: ["Keep", "New", "Same", "Up"].map { .init(bundle: EFIPath("\($0).kext"), executable: nil, infoPlist: EFIPath("Contents/Info.plist"), isEnabled: true) },
                acpi: [.init(path: EFIPath("A.aml"), isEnabled: true)], drivers: [.init(path: EFIPath("D.efi"), isEnabled: true)]
            )
            $0.versionsOnEFI = [EFIPath("Kexts/Up.kext"): "1.7.0", EFIPath("Kexts/Old.kext"): "2.1.0"]
            $0.versionsInFolder = [EFIPath("Kexts/Up.kext"): "1.7.1"]
        }
        let list = try #require(await list())
        #expect(list.config.map(\.result) == "Replace")
        #expect(list.groups.map(\.title) == ["ACPI", "Drivers", "Kexts"])
        #expect(list.groups.map(\.summary) == ["1 change", "Unchanged", "3 changes"])
        #expect(list.groups.map(\.count) == ["1 file", "1 file", "5 items"])
        let kexts = list.groups[2].rows
        #expect(kexts.map(\.name) == ["Keep.kext", "New.kext", "Old.kext", "Same.kext", "Up.kext"])
        #expect(kexts.map(\.result) == ["Keep from EFI", "Add", "Remove", "Unchanged", "Update"])
        #expect(kexts.map(\.onEFI) == ["Present", "–", "2.1.0", "Present", "1.7.0"])
        #expect(kexts.map(\.inFolder) == ["–", "Present", "–", "Present", "1.7.1"])
        #expect(kexts.map(\.tone) == [.neutral, .add, .remove, .neutral, .change])
        #expect(list.folderSummary == "config.plist, 1 ACPI file, 1 driver, 3 kexts")
        #expect(list.groups.map(list.startsOpen) == [true, false, true], "groups with changes")
    }

    @Test("A problem marks the row it belongs to, also deep inside a kext, and its group")
    func problems() async throws {
        await app.mac.set {
            $0.folderFiles["Kexts/Lilu.kext/Contents/MacOS/Lilu"] = "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
            $0.messages = ["Bad key"]
        }
        let list = try #require(await list())
        #expect(list.config?.result == "1 problem")
        #expect(list.config?.tone == .problem)
        #expect(list.groups.first?.rows.first?.tone == .problem)
        #expect(list.groups.first?.summary == "1 problem")
        #expect(list.groups.first?.tone == .problem)
    }

    @Test("While there are problems, only their groups start open, so that the explanation below is in view")
    func openGroups() async throws {
        await app.mac.set {
            $0.efi["ACPI/A.aml"] = "1"
            $0.folderFiles["ACPI/A.aml"] = "2"
            $0.config = ConfigDeclarations(kexts: [TestApp.lilu], acpi: [.init(path: EFIPath("A.aml"), isEnabled: true)])
            $0.messages = ["Bad key"]
        }
        let onlyConfig = try #require(await list())
        #expect(onlyConfig.groups.map(\.tone) == [.change, .change])
        #expect(onlyConfig.groups.map(onlyConfig.startsOpen) == [false, false])

        await app.mac.set { $0.folderFiles["Kexts/Lilu.kext/Contents/MacOS/Lilu"] = "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855" }
        await app.model.reload()
        guard case .editing(let editing) = app.model.screen, let edit = editing.edit else { Issue.record("\(app.model.screen)"); return }
        let inKext = ChangeList(edit)
        #expect(inKext.groups.map(inKext.startsOpen) == [false, true])
    }

    @Test("Kexts that do not match config.plist say so")
    func blocked() async throws {
        await app.mac.set {
            $0.folderFiles["Kexts/Extra.kext/x"] = "1"
            $0.config = ConfigDeclarations(kexts: [
                TestApp.lilu, .init(bundle: EFIPath("Gone.kext"), executable: nil, infoPlist: EFIPath("x"), isEnabled: true),
            ])
        }
        let list = try #require(await list())
        #expect(list.groups.last?.rows.map(\.result) == ["Not in config.plist", "Missing", "Update"])
        #expect(list.groups.last?.rows.map(\.tone) == [.problem, .problem, .change])
    }

    @Test("Review lists only what is written, and says why a kext is removed")
    func review() async throws {
        await app.mac.set { $0.efi["Kexts/Old.kext/x"] = "1" }
        await app.go(to: .review)
        guard case .reviewing(let review) = app.model.screen else { Issue.record("\(app.model.screen)"); return }
        let rows = ChangeList(review.edit).toWrite
        #expect(rows.map(\.name) == ["config.plist", "Lilu.kext", "Old.kext"])
        #expect(rows.map(\.place) == ["EFI/OC", "EFI/OC/Kexts", "EFI/OC/Kexts"])
        #expect(rows.last?.details == "Not in config.plist")
    }

    @Test("Every check is listed, also one that did not run")
    func checks() async throws {
        await app.mac.set { $0.validatorFails = true }
        await app.go(to: .edited)
        guard case .editing(let editing) = app.model.screen, let edit = editing.edit else { Issue.record("\(app.model.screen)"); return }
        let checks = ProgressStep.checks(edit, openCore: OpenCoreVersion("1.0.8")!)
        #expect(checks.count == Check.allCases.count - 1, "boot menu files count only for an upgrade")
        #expect(checks.last?.title == "ocvalidate 1.0.8")
        #expect(checks.last?.state == .failed)
        #expect(checks.last?.detail == "Could not run")
        #expect(checks.dropLast().allSatisfy { $0.state == .done })
    }

    @Test("When only keys are missing, they are counted", arguments: [
        ([ConfigFinding.missingKey("HideVerbose", in: "Drivers")], "1 missing key"),
        ([.missingKey("HideVerbose", in: "Drivers"), .missingKey("HideVerbose", in: "Drivers"), .missingKey("DeviceColors", in: "Generic"), .missingKey("Foo", in: "Output")], "3 missing keys"),
        ([.missingKey("HideVerbose", in: "Drivers"), .other("Bad key")], "2 problems"),
        ([.missingKey("NVRAM", in: "root")], "1 problem"),
        ([.unusedKey("A", in: "Output"), .unusedKey("B", in: "Output")], "1 problem"),
    ])
    func missingKeys(findings: [ConfigFinding], detail: String) async throws {
        await app.mac.set { $0.findings = findings }
        await app.go(to: .edited)
        guard case .editing(let editing) = app.model.screen, let edit = editing.edit else { Issue.record("\(app.model.screen)"); return }
        let check = try #require(ProgressStep.checks(edit, openCore: OpenCoreVersion("1.0.8")!).last)
        #expect(check.detail == detail)
        #expect(check.state == .failed)
        #expect(ChangeList(edit).config?.tone == .problem)
    }

    @Test("A missing key says where it belongs and what to add")
    func keysToAdd() {
        let drivers = ["OpenRuntime.efi", "HfsPlus.efi"].map { EFIPath($0) }, version = OpenCoreVersion("1.0.9")!
        func key(_ drivers: [EFIPath]) -> MissingConfigKey {
            .init(name: "HideVerbose", places: [ConfigSection("UEFI", "Drivers")], defaultValue: "<false/>", drivers: drivers)
        }
        let keys = Problem.missingKeys([key(drivers), .init(name: "Foo", places: ConfigSection.places(named: "Patch"))], needed: version).keysToAdd
        #expect(keys == [
            KeyToAdd(name: "HideVerbose", place: "UEFI → Drivers", note: "Missing for 2 drivers: OpenRuntime.efi, HfsPlus.efi", xml: "<key>HideVerbose</key>\n<false/>"),
            KeyToAdd(name: "Foo", place: "ACPI → Patch, Booter → Patch or Kernel → Patch", note: "Its default is not known", xml: nil),
        ])
        #expect(Problem.missingKeys([key([drivers[0]])], needed: version).keysToAdd.first?.note == "Missing for OpenRuntime.efi")
        #expect(Problem.missingKeys([key([])], needed: version).keysToAdd.map(\.note) == [nil])
        #expect(Problem.ocvalidate("Bad key").keysToAdd.isEmpty)
    }
}

@MainActor
@Suite("T4.3, T4.6 The steps on screen")
struct StepListTests {
    let drive = "disk0s1"

    private func writing(_ kind: AppModel.Writing.Kind, _ stages: [Stage]) -> AppModel.Writing {
        var writing = AppModel.Writing(backup: .sample(), kind: kind)
        stages.forEach { writing.advance(to: $0) }
        return writing
    }

    private func finished(_ outcome: WriteOutcome, _ stages: [Stage], kind: AppModel.Writing.Kind = .edit) -> [ProgressStep] {
        ProgressStep.finished(AppModel.Finished(writing: writing(kind, stages), outcome: outcome, wasResumed: false, editing: nil), device: drive)
    }

    @Test("A write moves forward one step at a time", arguments: [
        ([Stage.checking], [ProgressStep.State.current, .waiting, .waiting]),
        ([.checking, .writing], [.done, .current, .waiting]),
        ([.checking, .writing, .verifying], [.done, .done, .current]),
        ([.checking, .writing, .verifying, .restoring], [.done, .failed, .current]),
        ([.checking, .writing, .verifying, .restoring, .verifying], [.done, .failed, .current]),
        ([.checking, .writing, .restoring], [.done, .failed, .current]),
    ])
    func writeSteps(stages: [Stage], states: [ProgressStep.State]) {
        #expect(ProgressStep.writing(writing(.edit, stages), device: drive).map(\.state) == states)
    }

    @Test("While a restore first backs up the current EFI, nothing looks written yet")
    func restoreSteps() {
        let steps = ProgressStep.writing(writing(.restore, [.checking, .reading, .verifying]), device: drive)
        #expect(steps.map(\.title) == ["Check the backup", "Write the backup to disk0s1", "Read it back and compare"])
        #expect(steps.map(\.state) == [.current, .waiting, .waiting])
        let openCore = ProgressStep.writing(writing(.restoreOpenCore, [.checking, .reading, .verifying]), device: drive)
        #expect(openCore.map(\.title) == ["Back up the current EFI", "Write EFI/OC from the backup to disk0s1", "Read it back and compare"])
        #expect(openCore.map(\.state) == [.current, .waiting, .waiting])
    }

    @Test("The step that waits for the password says so")
    func password() {
        #expect(ProgressStep.copying(.waitingForPassword).first?.detail == "Waiting for your password")
        #expect(ProgressStep.copying(.reading).first?.detail == nil)
        #expect(ProgressStep.writing(writing(.edit, [.waitingForPassword]), device: drive).first?.detail == "Waiting for your password")
        #expect(ProgressStep.writing(writing(.edit, [.waitingForPassword, .checking]), device: drive).first?.detail == nil)
    }

    @Test("The end shows what worked and what did not")
    func ends() {
        let all: [Stage] = [.checking, .writing, .verifying]
        #expect(finished(.written, all).allSatisfy { $0.state == .done })
        #expect(finished(.rolledBack, all + [.restoring]).map(\.state) == [.done, .failed, .done])
        #expect(finished(.damaged, all + [.restoring]).map(\.state) == [.done, .failed, .failed])
        #expect(finished(.interrupted, [.checking, .writing]).map(\.state) == [.done, .failed])
        #expect(finished(.notWritten(.changed), [.checking]).map(\.state) == [.failed])
        #expect(finished(.restored, all, kind: .repair).allSatisfy { $0.state == .done })
    }

    @Test("Getting ready ends with ocvalidate, or with the step that failed")
    func gettingReady() async {
        #expect(ProgressStep.copying(.reading).map(\.state) == [.current, .waiting, .waiting])
        let app = await TestApp()
        await app.go(to: .identified)
        guard case .identified(let ready) = app.model.screen else { Issue.record("\(app.model.screen)"); return }
        #expect(ProgressStep.identified(ready.readiness).map(\.title) == [
            "Read the EFI twice and compared", "Saved a backup", "Found OpenCore 1.0.8 RELEASE", "ocvalidate 1.0.8 is ready",
        ])
        #expect(ProgressStep.identified(ready.readiness).allSatisfy { $0.state == .done })
        #expect(ProgressStep.identified(.notRecognized).map(\.state) == [.done, .done, .failed])
        #expect(ProgressStep.identified(.notInstalled).last?.title == "OpenCore not found")
        let offline = ProgressStep.identified(.validatorUnavailable(OpenCoreBuild(version: OpenCoreVersion("1.0.8")!, type: .release), .offline))
        #expect(offline.map(\.state) == [.done, .done, .done, .failed])
        #expect(offline.last?.detail == Texts.text(for: .offline))
    }
}

@MainActor
@Suite("T4.2 Names and warnings")
struct NameTests {
    private func writing(_ kind: AppModel.Writing.Kind) -> AppModel.Writing { AppModel.Writing(backup: .sample(), kind: kind) }

    @Test("The sidebar names the OpenCore version once it is known, for each drive")
    func openCore() async {
        let app = await TestApp()
        await app.go(to: .start)
        #expect(app.model.subtitle(of: .ssd) == "disk0s1")
        await app.model.copy()
        #expect(app.model.subtitle(of: .ssd) == "OpenCore 1.0.8 · disk0s1")
        #expect(app.model.subtitle(of: .usb) == "disk4s1")
    }

    @Test("After a restore, the version is the one of the backup")
    func openCoreAfterRestore() async {
        let app = await TestApp()
        await app.mac.set { $0.saved = [.sample()]; $0.backupFiles["old"] = ["OpenCore.efi": "77"] }
        await app.go(to: .start)
        await app.model.copy()
        await app.model.askToRestore(.sample())
        await app.model.restore()
        #expect(app.model.subtitle(of: .ssd) == "OpenCore not recognized · disk0s1")
    }

    @Test("A mounted EFI is announced to be unmounted before the copy")
    func mounted() {
        #expect(Texts.beforeCopy(isMounted: true) == "This EFI is mounted. macOS will unmount it first, then ask for your password. This step only reads the EFI.")
        #expect(Texts.beforeCopy(isMounted: false) == "This step only reads the EFI. macOS will ask for your password.")
    }

    @Test("Only a damaged EFI says not to restart", arguments: [
        (WriteOutcome.written, false), (.rolledBack, false), (.notWritten(.changed), false), (.damaged, true), (.interrupted, true),
    ])
    func restart(outcome: WriteOutcome, warns: Bool) {
        for kind in [AppModel.Writing.Kind.edit, .restoreOpenCore, .restore, .repair] {
            let text = Texts.title(of: outcome, kind) + " " + Texts.details(of: outcome, writing(kind), drive: "Internal SSD")
            #expect(text.lowercased().contains("not restart") == warns)
        }
    }

    @Test("When efi-safe refuses to write, its reason is shown")
    func refused() {
        let outcome = WriteOutcome.notWritten(.refused("Empty kext: /EFI/OC/Kexts/A.kext"))
        #expect(Texts.title(of: outcome, .edit) == "The last check stopped the write")
        #expect(Texts.details(of: outcome, writing(.edit), drive: "Internal SSD") == "Nothing was written. Empty kext: /EFI/OC/Kexts/A.kext")
    }

    @Test("A restore says how much of the EFI it put back")
    func restored() {
        #expect(Texts.title(of: .restored, .restoreOpenCore) == "EFI/OC restored and verified")
        #expect(Texts.details(of: .restored, writing(.restoreOpenCore), drive: "Internal SSD") == "EFI/OC of Internal SSD is again as it was in the backup. The files outside it have not changed.")
        #expect(Texts.title(of: .restored, .restore) == "Backup restored and verified")
        #expect(Texts.details(of: .rolledBack, writing(.restoreOpenCore), drive: "Internal SSD") == "Internal SSD is as it was before the restore.")
    }

    @Test("Why a restore was not possible")
    func restoreErrors() {
        #expect(Texts.message(for: ApplyFailure.full(needed: 5_000_000, available: 2_000_000)) == "There is not enough free space on the EFI partition. 2930 KB more are needed.")
        #expect(Texts.message(for: ApplyFailure.full(needed: 1025, available: 1024)) == "There is not enough free space on the EFI partition. 1 KB more is needed.")
        #expect(Texts.message(for: OpenCoreRestore.Refusal.alreadyTheSame) == "EFI/OC is already the same as in this backup. Nothing was written.")
        #expect(Texts.message(for: OpenCoreRestore.Refusal.notInBackup) == "This backup contains no files in EFI/OC.")
    }
}
