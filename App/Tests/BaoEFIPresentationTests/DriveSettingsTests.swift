import BaoEFIApplication
import BaoEFIDomain
@testable import BaoEFIPresentation
@testable import BaoEFITestSupport
import Testing

extension TestApp {
    /// What config.plist says on the EFI and in the folder. Something else in it differs, too.
    func configs(efi: DriveValues, folder: DriveValues) async {
        await mac.set { $0.configs = ["1": .init(rest: "a", values: efi), "2": .init(rest: "b", values: folder)] }
    }

    var editing: AppModel.Editing? { if case .editing(let editing) = model.screen { editing } else { nil } }
    var list: ChangeList? { editing?.edit.map(ChangeList.init) }
    func row(_ setting: DriveSetting) -> ChangeList.Setting? { list?.settings.first { $0.setting == setting } }
}

@MainActor
@Suite("T6.5 The settings of the drive on the Edit screen")
struct SettingRowTests {
    let app: TestApp

    init() async {
        app = await TestApp()
        await app.configs(efi: .with(target: 3), folder: .with(target: 65, serials: .sample))
    }

    @Test("SSD: what stays is listed below config.plist, without a menu if there is no other choice (AT-06)")
    func ssd() async throws {
        await app.go(to: .edited)
        let list = try #require(app.list)
        #expect(list.config?.result == "Replace")
        #expect(list.settings.map(\.name) == ["Target", "ApplePanic", "Serial numbers"])
        #expect(list.settings.map(\.details) == ["Misc → Debug", "Misc → Debug", "4 settings"])
        #expect(list.settings.map(\.onEFI) == ["3", "On", "Hidden"])
        #expect(list.settings.map(\.inFolder) == ["65", "On", "Sample"])
        #expect(list.settings.map(\.result) == ["Keep from EFI", "Unchanged", "Keep from EFI"])
        #expect(list.settings.allSatisfy { $0.tone == .neutral && $0.options.isEmpty })
        #expect(list.startsWithSettingsOpen)
        #expect(app.model.canReview)
        #expect(Note(list: list) == nil)
    }

    @Test("Values are shown, except serial numbers (AT-14, AT-21)")
    func values() async throws {
        await app.configs(
            efi: .unreadable, folder: .with(target: 0, applePanic: false, serials: SerialNumbers(mlb: "", rom: [], serialNumber: "", uuid: ""))
        )
        await app.go(to: .edited)
        #expect(app.list?.settings.map(\.onEFI) == ["–", "–", "–"])
        #expect(app.list?.settings.map(\.inFolder) == ["0", "Off", "Empty"])
    }

    @Test("SSD whose Target is not 3: it says what will happen and why (AT-15)")
    func setTo3() async throws {
        await app.configs(efi: .with(target: 65), folder: .with(target: 65))
        await app.go(to: .edited)
        #expect(app.row(.target)?.result == "Set to 3")
        #expect(app.row(.target)?.tone == .change)
        #expect(app.row(.target)?.options.isEmpty == true)
        #expect(try Note(list: #require(app.list)) == Note(
            title: "Target will be set to 3",
            details: "This drive always gets 3, so OpenCore writes no log file to it. To look into boot problems, start from the USB drive."
        ))
        #expect(app.model.canReview)
    }

    @Test("Something with another usable value has a menu (R6)")
    func menu() async throws {
        await app.configs(efi: .with(target: 3), folder: .with(target: 65, applePanic: false, serials: .others))
        await app.go(to: .edited)
        #expect(app.row(.applePanic)?.options == [
            .init(source: .efi, title: "Keep from EFI (On)", isUsable: true), .init(source: .folder, title: "Use folder (Off)", isUsable: true),
        ])
        #expect(app.row(.serials)?.options.map(\.title) == ["Keep from EFI", "Use folder"])
        #expect(app.row(.target)?.options.isEmpty == true)

        await app.model.choose(.folder, for: .applePanic)
        #expect(app.row(.applePanic)?.result == "Use folder")
        #expect(app.row(.applePanic)?.tone == .change)
        #expect(app.row(.serials)?.result == "Keep from EFI")
        await app.model.choose(.folder, for: .serials)
        #expect(app.list?.settings.map(\.result) == ["Keep from EFI", "Use folder", "Use folder"], "the earlier choice stays")
        #expect(app.model.canReview)
    }

    @Test("The menu itself: the current one is marked, and marking another one chooses it")
    func marks() async throws {
        await app.configs(efi: .with(target: 3), folder: .with(target: 65, applePanic: false))
        await app.go(to: .edited)
        #expect(app.model[uses: .efi, for: .applePanic])
        #expect(!app.model[uses: .folder, for: .applePanic])
        app.model[uses: .folder, for: .applePanic] = true
        #expect(await app.eventually { app.row(.applePanic)?.result == "Use folder" })
        #expect(!app.model[uses: .efi, for: .applePanic])
        #expect(app.model[uses: .folder, for: .applePanic])
        await app.mac.clearCalls()
        // The menu does this when the marked one is clicked. It stays.
        app.model[uses: .folder, for: .applePanic] = false
        for _ in 1...50 { await Task.yield() }
        #expect(await app.mac.calls.isEmpty)
    }

    @Test("A choice reads and checks everything again")
    func readsAgain() async throws {
        await app.configs(efi: .with(target: 3), folder: .with(target: 65, applePanic: false))
        await app.go(to: .edited)
        await app.mac.clearCalls()
        await app.during("read folder", { await app.model.choose(.folder, for: .applePanic) }) {
            #expect(app.editing?.isReading == true)
            #expect(!app.model.canReview)
        }
        #expect(await app.mac.calls.contains("ocvalidate 1.0.8 on working copy"))
        await app.mac.clearCalls()
        await app.model.choose(.folder, for: .applePanic)
        #expect(await app.mac.calls.isEmpty, "it is the current one")
        await app.model.choose(.folder, for: .target)
        #expect(await app.mac.calls.isEmpty, "that cannot be chosen")
    }

    @Test("Reload and another folder forget the choices (AT-19)", arguments: [true, false])
    func reset(reloads: Bool) async throws {
        await app.configs(efi: .with(target: 3), folder: .with(target: 65, serials: .others))
        await app.go(to: .edited)
        await app.model.choose(.folder, for: .serials)
        #expect(app.row(.serials)?.result == "Use folder")
        if reloads { await app.model.reload() } else { await app.model.chooseFolder(FolderPath("/other")) }
        #expect(app.row(.serials)?.result == "Keep from EFI")
    }

    @Test("Real serial numbers only in the folder: a choice is asked for (AT-11)")
    func undecided() async throws {
        await app.configs(efi: .with(serials: .sample), folder: .with())
        await app.go(to: .edited)
        let row = try #require(app.row(.serials))
        #expect(row.result == "Choose…")
        #expect(row.tone == .problem)
        #expect(row.options == [
            .init(source: .efi, title: "Keep from EFI (sample)", isUsable: false), .init(source: .folder, title: "Use folder", isUsable: true),
        ])
        #expect(app.list?.config?.result == "1 problem")
        #expect(app.model.reviewHint == "Fix 1 problem to continue")
        await app.model.choose(.efi, for: .serials)
        #expect(app.row(.serials)?.result == "Choose…")
        await app.model.choose(.folder, for: .serials)
        #expect(app.model.canReview)
    }

    @Test("A folder with samples for another model (AT-12)")
    func otherModel() async throws {
        await app.configs(efi: .with(), folder: .with(serials: .sample, model: "MacBookPro16,4"))
        await app.go(to: .edited)
        #expect(app.row(.serials)?.options.map(\.title) == ["Keep from EFI", "Use folder (sample)"])
        #expect(app.row(.serials)?.options.map(\.isUsable) == [true, false])
    }

    @Test("Values that cannot be read from the EFI: both rows ask, for one problem (AT-14)")
    func unreadable() async throws {
        await app.configs(efi: .unreadable, folder: .with(target: 65))
        await app.go(to: .edited)
        #expect(app.list?.settings.map(\.result) == ["Set to 3", "Choose…", "Choose…"])
        #expect(app.row(.applePanic)?.options.map(\.title) == ["Keep from EFI (–)", "Use folder (On)"])
        #expect(app.list?.config?.result == "1 problem")
    }

    @Test("Samples on both sides are a problem of that row, with nothing to choose (AT-07)")
    func samples() async throws {
        await app.configs(efi: .with(serials: .sample), folder: .with(serials: .sample))
        await app.go(to: .edited)
        #expect(app.row(.serials)?.result == "1 problem")
        #expect(app.row(.serials)?.tone == .problem)
        #expect(app.row(.serials)?.options.isEmpty == true)
        #expect(app.list?.startsWithSettingsOpen == true)
        #expect(!app.model.canReview)
    }

    @Test("Problems mark the row they are about")
    func rowsOfProblems() async throws {
        await app.configs(efi: .with(), folder: .with(target: nil, automatic: false, unclear: [.target]))
        await app.go(to: .edited)
        #expect(app.list?.settings.map(\.result) == ["1 problem", "Unchanged", "1 problem"])
        #expect(app.list?.config?.result == "2 problems")

        await app.configs(efi: .with(), folder: .with(serials: .others))
        await app.mac.set { $0.messages = ["PlatformInfo->Generic->MLB is borked!"] }
        await app.model.reload()
        #expect(app.row(.serials)?.result == "1 problem")
        #expect(app.row(.serials)?.options.count == 2, "the way out is to use the folder")
    }

    @Test("While a key in the folder is unclear, only the row it belongs to is marked", arguments: [
        (DriveValues.with(target: nil, serials: .sample, unclear: [.target]), ["1 problem", "Unchanged", "Keep from EFI"]),
        (.with(target: 65, applePanic: nil, serials: .sample, unclear: [.applePanic]), ["Keep from EFI", "1 problem", "Keep from EFI"]),
        (.with(target: 65, serials: nil, unclear: [.mlb]), ["Keep from EFI", "Unchanged", "1 problem"]),
        (.with(target: 65, serials: nil, model: nil, unclear: [.model]), ["Keep from EFI", "Unchanged", "1 problem"]),
    ])
    func unclear(folder: DriveValues, results: [String]) async {
        await app.configs(efi: .with(target: 3), folder: folder)
        await app.go(to: .edited)
        #expect(app.list?.settings.map(\.result) == results)
        #expect(app.list?.settings.allSatisfy { $0.options.isEmpty } == true)
        #expect(app.model.reviewHint == "Fix 1 problem to continue")
    }

    @Test("Serial numbers that OpenCore does not use on the EFI: a choice is asked for")
    func unusedOnEFI() async {
        await app.configs(efi: .with(automatic: false), folder: .with(serials: .sample))
        await app.go(to: .edited)
        #expect(app.row(.serials)?.result == "Choose…")
        #expect(app.row(.serials)?.options.map(\.title) == ["Keep from EFI", "Use folder (sample)"])
        #expect(app.model.reviewHint == "Fix 1 problem to continue")
        await app.model.choose(.efi, for: .serials)
        #expect(app.model.canReview)
    }

    @Test("The settings start closed when they are all the same, or when the problem is another one")
    func startsClosed() async throws {
        await app.configs(efi: .with(), folder: .with())
        await app.go(to: .edited)
        #expect(app.list?.startsWithSettingsOpen == false)
        await app.configs(efi: .with(), folder: .with(target: 65))
        await app.mac.set { $0.messages = ["Bad key"] }
        await app.model.reload()
        #expect(app.list?.config?.result == "1 problem")
        #expect(app.list?.startsWithSettingsOpen == false)
    }

    @Test("The check says that the copy differs from the folder on purpose")
    func checkDetails() async throws {
        func detail() throws -> String? {
            let edit = try #require(app.editing?.edit)
            return ProgressStep.checks(edit, openCore: OpenCoreVersion("1.0.8")!).first { $0.title == "Copied files match your folder" }?.detail
        }
        await app.go(to: .edited)
        #expect(try detail() == "Except the drive-specific settings")
        await app.configs(efi: .with(), folder: .with())
        await app.model.reload()
        #expect(try detail() == nil)
        await app.mac.set { $0.editorIsCareless = true }
        await app.configs(efi: .with(), folder: .with(target: 65))
        await app.model.reload()
        #expect(try detail() == "1 problem")
    }

    @Test("A drive that is connected in another way cannot be reviewed, and it says so (AT-33)")
    func connectedDifferently() async {
        await app.go(to: .edited)
        #expect(app.model.canReview)
        await app.mac.set { $0.connected[0].connection = .usb }
        await app.model.refresh()
        #expect(!app.model.canReview)
        #expect(app.model.reviewHint == "The drive is connected in another way, so copy the EFI again")
        await app.mac.set { $0.connected = [] }
        await app.model.refresh()
        #expect(app.model.reviewHint == "The drive is not connected")
    }
}

@MainActor
@Suite("T6.5 The settings of the drive on the Review screen")
struct ReviewSettingsTests {
    private func note(efi: DriveValues, folder: DriveValues) async -> String? {
        let app = await TestApp()
        await app.configs(efi: efi, folder: folder)
        await app.go(to: .review)
        guard case .reviewing(let review) = app.model.screen else { return nil }
        return ChangeList(review.edit).settingsNote
    }

    @Test("Says what stays on the SSD (AT-01)")
    func kept() async {
        #expect(await note(efi: .with(target: 3), folder: .with(target: 65, serials: .sample)) == "Kept from the EFI: Target 3 (folder has 65), serial numbers")
    }

    @Test("Says that Target is set, and what stays")
    func set() async {
        #expect(await note(efi: .with(target: 65, applePanic: false), folder: .with(target: 65, serials: .sample))
            == "Target set to 3 (folder has 65). Kept from the EFI: ApplePanic Off (folder has On), serial numbers")
    }

    @Test("Target that is right in the folder and wrong on the EFI")
    func alreadyRight() async {
        #expect(await note(efi: .with(target: 65), folder: .with(target: 3)) == "Target set to 3 (EFI has 65)")
        #expect(await note(efi: .with(target: nil, unclear: [.target]), folder: .with(target: 3)) == "Target set to 3")
    }

    @Test("Says that OpenCore starts to use the serial numbers, even if they stay the same")
    func automaticTurnedOn() async {
        let sentence = "Automatic turned on (EFI has it off), so OpenCore will use the serial numbers"
        #expect(await note(efi: .with(automatic: false), folder: .with()) == sentence)
        let app = await TestApp()
        await app.configs(efi: .with(automatic: false), folder: .with(serials: .sample))
        await app.go(to: .edited)
        await app.model.choose(.efi, for: .serials)
        app.model.review()
        guard case .reviewing(let review) = app.model.screen else { Issue.record("\(app.model.screen)"); return }
        #expect(ChangeList(review.edit).settingsNote == "Kept from the EFI: serial numbers. " + sentence)
    }

    @Test("Nobody knows whether Automatic was on when the EFI cannot be read")
    func unreadableEFI() async {
        let app = await TestApp()
        await app.configs(efi: .unreadable, folder: .with(target: 3))
        await app.go(to: .edited)
        await app.model.choose(.folder, for: .applePanic)
        await app.model.choose(.folder, for: .serials)
        app.model.review()
        guard case .reviewing(let review) = app.model.screen else { Issue.record("\(app.model.screen)"); return }
        #expect(ChangeList(review.edit).settingsNote == "Target set to 3. From the folder: ApplePanic On (EFI has –), serial numbers")
    }

    @Test("Nothing to say when nothing differs")
    func nothing() async {
        #expect(await note(efi: .with(), folder: .with()) == nil)
    }

    @Test("Serial numbers that are replaced are named, too")
    func chosen() async {
        let app = await TestApp()
        await app.configs(efi: .with(target: 3), folder: .with(target: 65, applePanic: false, serials: .others))
        await app.go(to: .edited)
        await app.model.choose(.folder, for: .serials)
        await app.model.choose(.folder, for: .applePanic)
        app.model.review()
        guard case .reviewing(let review) = app.model.screen else { Issue.record("\(app.model.screen)"); return }
        #expect(ChangeList(review.edit).settingsNote == "Kept from the EFI: Target 3 (folder has 65). From the folder: ApplePanic Off (EFI has On), serial numbers")
    }
}

@MainActor
@Suite("T6.5 Target when a backup is restored")
struct RestoreTargetTests {
    let app: TestApp

    /// A backup of an SSD with Target 65.
    init() async {
        app = await TestApp()
        await app.mac.set {
            $0.saved = [.sample()]
            $0.configs = ["0": .init(rest: "old", values: .with(target: 65))]
            $0.outcome = .written
        }
        await app.go(to: .start)
    }

    private var asking: AppModel.RestoreQuestion? { if case .askingToRestore(let question) = app.model.screen { question } else { nil } }
    private var finished: AppModel.Finished? { if case .finished(let finished) = app.model.screen { finished } else { nil } }
    private func details(_ finished: AppModel.Finished) -> String { Texts.details(of: finished.outcome, finished.writing, drive: "Internal SSD") }

    @Test("The question says that Target will be 3, and so does the result (AT-22, AT-34)")
    func setTo3() async throws {
        await app.model.askToRestore(.sample())
        #expect(asking?.target == .setTo3(from: 65))
        #expect(Texts.value(of: .setTo3(from: 65)) == "65 in backup, set to 3")
        #expect(asking?.note == nil)
        await app.model.restore()
        let finished = try #require(finished)
        #expect(finished.outcome == .restored)
        #expect(details(finished) == "EFI/OC of Internal SSD is again as it was in the backup, except Target, which is now 3. The files outside it have not changed.")
        #expect(finished.note == nil)
    }

    @Test("If it cannot be changed, the question warns before anything is written (AT-26)")
    func cannotChange() async throws {
        await app.mac.set { $0.configs["0"]?.values = .with(target: nil, unclear: [.target]) }
        await app.model.askToRestore(.sample())
        #expect(Texts.value(of: .cannotChange) == "Cannot be set to 3")
        #expect(asking?.note == Note(
            title: "config.plist goes back exactly as it was",
            details: "It cannot be changed safely, so OpenCore may write a log file to this drive at every start."
        ))
        await app.model.restore()
        #expect(try details(#require(finished)) == "EFI/OC of Internal SSD is again as it was in the backup. The files outside it have not changed.")
    }

    @Test("A backup that has 3 already, or one of a USB drive, looks as before (AT-28)")
    func asInBackup() async throws {
        await app.mac.set { $0.configs["0"]?.values = .with(target: 3) }
        await app.model.askToRestore(.sample())
        #expect(asking?.target == .asInBackup)
        #expect(Texts.value(of: .asInBackup) == nil)
        #expect(asking?.note == nil)
        await app.model.restore()
        #expect(try details(#require(finished)) == "EFI/OC of Internal SSD is again as it was in the backup. The files outside it have not changed.")
    }

    /// Restores the whole partition, as after a finding.
    private func restoreAll() async {
        await app.mac.set { $0.fileSystemMessage = "Bad FAT" }
        await app.model.askToRestore(.sample())
        await app.model.restore()
        await app.mac.set { $0.fileSystemMessage = nil; $0.outcome = .restored }
        #expect(asking?.note == nil, "the question about the whole partition is only about that")
        await app.model.restore()
    }

    @Test("After the whole partition, it says what Target is and offers to set it (AT-27)")
    func wholePartition() async throws {
        await restoreAll()
        let result = try #require(finished)
        #expect(result.note == Note(title: "Target is 65, as in the backup", details: "OpenCore writes a log file to this drive at every start."))
        #expect(result.canSetTarget)
        await app.mac.set { $0.outcome = .written; $0.efi = ["OpenCore.efi": "a8", "config.plist": "0"] }
        await app.model.setTarget()
        #expect(asking?.backup.id == "old")
        #expect(asking?.scope == .openCore)
        #expect(asking?.target == .setTo3(from: 65))
        app.model.cancelRestore()
        #expect(finished?.canSetTarget == true, "back to the same result")
        await app.model.setTarget()
        await app.model.restore()
        #expect(finished?.writing.setsTarget == true)
        #expect(finished?.note == nil)
    }

    @Test("Other values of Target, and a config.plist that cannot be edited (AT-26, AT-36)", arguments: [
        (Int?(0), true, "Target is 0, as in the backup", "This drive should have 3."),
        (65, false, "Target is 65, as in the backup", "OpenCore writes a log file to this drive at every start."),
        (nil, false, "config.plist is exactly as in the backup", "Its Target could not be read, so OpenCore may write a log file to this drive at every start."),
    ])
    func otherValues(value: Int?, canBeSet: Bool, title: String, details: String) async throws {
        await app.mac.set {
            $0.configs["0"]?.values = .with(target: value, unclear: value == nil ? [.target] : [])
            $0.editingFails = !canBeSet
        }
        await restoreAll()
        #expect(finished?.note == Note(title: title, details: details))
        #expect(finished?.canSetTarget == canBeSet)
        await app.model.setTarget()
        #expect((asking != nil) == canBeSet)
    }

    @Test("The same after the app was closed during the restore (AT-39)", arguments: [PendingWrite.Kind.restore, .restoreOpenCore])
    func resumed(kind: PendingWrite.Kind) async throws {
        let app = await TestApp()
        await app.mac.set {
            $0.configs = ["0": .init(rest: "old", values: .with(target: 65))]
            $0.pending = PendingWrite(backup: .sample(), kind: kind, setsTarget: kind == .restoreOpenCore)
            $0.statuses = [.finished(kind == .restore ? .restored : .written)]
        }
        await app.model.launch()
        guard case .finished(let finished) = app.model.screen else { Issue.record("\(app.model.screen)"); return }
        #expect(finished.canSetTarget == (kind == .restore))
        #expect((finished.note != nil) == (kind == .restore))
        #expect(finished.writing.setsTarget == (kind == .restoreOpenCore))
    }

    @Test("Nothing about Target after an edit, or when the restore did not succeed")
    func otherEnds() async throws {
        await app.mac.set { $0.configs = ["2": .init(rest: "b", values: .with(target: 65))] }
        await app.model.copy()
        await app.model.continueToEdit()
        await app.model.chooseFolder(TestApp.folder)
        app.model.review()
        await app.model.write()
        #expect(finished?.outcome == .written)
        #expect(finished?.note == nil)
    }
}
