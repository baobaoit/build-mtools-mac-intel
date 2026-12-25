import BaoEFIApplication
import BaoEFIDomain
@testable import BaoEFIPresentation
@testable import BaoEFITestSupport
import Testing

@MainActor
@Suite("T4.1 From one step to the next")
struct StepTests {
    @Test("The whole way: copy, edit, review, write, done")
    func wholeWay() async {
        let app = await TestApp()
        await app.go(to: .start)
        #expect(app.model.screen == .start)
        #expect(app.model.step == .copy)
        await app.model.copy()
        guard case .identified(let identified) = app.model.screen else { Issue.record("\(app.model.screen)"); return }
        #expect(identified.canContinue)
        await app.model.continueToEdit()
        #expect(app.model.step == .edit)
        await app.model.chooseFolder(TestApp.folder)
        #expect(app.model.step == .edit)
        app.model.review()
        #expect(app.model.step == .review)
        await app.model.write()
        guard case .finished(let finished) = app.model.screen else { Issue.record("\(app.model.screen)"); return }
        #expect(app.model.step == .write)
        #expect(finished.outcome == .written)
        app.model.done()
        #expect(app.model.screen == .start)
        #expect(await app.mac.calls.filter { $0.hasPrefix("write") } == ["write disk0s1"])
    }

    @Test("Writing is possible only from Review", arguments: [TestApp.Place.start, .identified, .folder, .edited, .written])
    func onlyFromReview(place: TestApp.Place) async {
        let app = await TestApp()
        await app.go(to: place)
        let before = await app.mac.calls.filter { $0.hasPrefix("write") }.count
        await app.model.write()
        #expect(await app.mac.calls.filter { $0.hasPrefix("write") }.count == before)
    }

    @Test("Every action does nothing on a screen where it does not belong", arguments: [TestApp.Place.start, .identified, .folder, .edited, .review, .written])
    func wrongPlace(place: TestApp.Place) async {
        let app = await TestApp()
        await app.go(to: place)
        let screen = app.model.screen
        if place != .start { await app.model.copy() }
        if place != .identified { await app.model.continueToEdit(); await app.model.tryAgain() }
        if place != .folder && place != .edited { await app.model.chooseFolder(TestApp.folder); await app.model.reload() }
        if place != .edited { app.model.review() }
        if place != .review { app.model.backToEdit() }
        if place != .written { app.model.done() }
        await app.model.restore()
        await app.model.repair()
        #expect(app.model.screen == screen)
    }

    @Test("Back from Review keeps the edit")
    func back() async {
        let app = await TestApp()
        await app.go(to: .review)
        app.model.backToEdit()
        guard case .editing(let editing) = app.model.screen else { Issue.record("\(app.model.screen)"); return }
        #expect(editing.edit?.plan.toWrite.count == 2)
        #expect(app.model.canReview)
    }

    @Test("Discarding ends the work, and a result that comes later is ignored")
    func discard() async {
        let app = await TestApp()
        await app.go(to: .folder)
        await app.during("read folder", { await app.model.chooseFolder(TestApp.folder) }) {
            guard case .editing(let editing) = app.model.screen else { Issue.record("\(app.model.screen)"); return }
            #expect(editing.isReading)
            #expect(!app.model.canReview)
            app.model.discard()
            #expect(app.model.screen == .start)
        }
        #expect(app.model.screen == .start)
        #expect(app.model.message == nil)
    }
}

@MainActor
@Suite("T4.2 Sidebar")
struct SidebarTests {
    @Test("The first usable drive is selected, and the list follows the drives")
    func follows() async throws {
        let app = await TestApp()
        await app.model.launch()
        let task = Task { await app.model.followPartitions() }
        #expect(await app.eventually { app.model.partitions != nil })
        #expect(app.model.selection == EFIPartition.ssd.id)
        #expect(app.model.partitions?.entries.map(\.partition.device) == ["disk0s1", "disk4s1"])

        app.model.chosenDrive = EFIPartition.usb.id
        app.model.chosenDrive = nil
        #expect(app.model.chosenDrive == EFIPartition.usb.id)
        await app.mac.connect([.ssd])
        #expect(await app.eventually { app.model.partitions?.entries.count == 1 })
        #expect(app.model.selection == EFIPartition.ssd.id)
        await app.mac.connect([])
        #expect(await app.eventually { app.model.partitions?.entries.isEmpty == true })
        #expect(app.model.selection == nil)
        await app.mac.finishChanges()
        await task.value
    }

    @Test("Cloned drives are locked, with the reason")
    func locked() async {
        let app = await TestApp()
        var clone = EFIPartition.ssd
        clone.device = "disk5s1"
        await app.mac.set { [clone] in $0.connected = [.ssd, clone, .usb] }
        await app.go(to: .start)
        #expect(app.model.selection == EFIPartition.usb.id)
        app.model.select(EFIPartition.ssd.id)
        #expect(app.model.selection == EFIPartition.usb.id)
        #expect(app.model.partitions?.entries.first?.lock.map(Texts.reason) == "disk0s1 and disk5s1 have the same ID, usually because one drive was cloned. Disconnect one of them.")
    }

    @Test("If the drives cannot be listed, it says so and can try again")
    func listFails() async {
        let app = await TestApp()
        await app.mac.set { $0.listFails = true }
        await app.go(to: .start)
        #expect(app.model.partitions == nil)
        #expect(app.model.cannotListDrives)
        await app.mac.set { $0.listFails = false }
        await app.model.refresh()
        #expect(app.model.partitions?.entries.count == 2)
        #expect(!app.model.cannotListDrives)
        #expect(app.model.selection == EFIPartition.ssd.id)
    }

    @Test("Refresh lists the drives again and keeps the old list until then")
    func refresh() async {
        let app = await TestApp()
        await app.go(to: .start)
        #expect(app.model.canRefresh)
        #expect(!app.model.isRefreshing)
        await app.mac.set { $0.connected = [.ssd] }
        await app.during("list drives", { await app.model.refresh() }) {
            #expect(app.model.isRefreshing)
            #expect(!app.model.canRefresh)
            #expect(app.model.partitions?.entries.count == 2)
        }
        #expect(!app.model.isRefreshing)
        #expect(app.model.partitions?.entries.count == 1)
    }

    @Test("When a refresh fails, the old list stays, with the time it was made")
    func refreshFails() async {
        let app = await TestApp()
        await app.go(to: .start)
        await app.mac.set { $0.listFails = true }
        await app.model.refresh()
        #expect(app.model.cannotListDrives)
        #expect(app.model.partitions?.entries.count == 2)
        #expect(app.model.listedAt == Timestamp(secondsSince1970: 1_798_000_000))
        #expect(app.model.canRefresh)
        #expect(app.model.message == nil, "it is said next to the list")
        await app.mac.set { $0.listFails = false }
        await app.model.refresh()
        #expect(!app.model.cannotListDrives)
    }

    @Test("The list still follows the drives after it could not be made once")
    func followsAfterError() async {
        let app = await TestApp()
        await app.mac.set { $0.listFails = true }
        await app.model.launch()
        let task = Task { await app.model.followPartitions() }
        #expect(await app.eventually { app.model.cannotListDrives })
        await app.mac.set { $0.listFails = false }
        await app.mac.connect([.ssd, .usb])
        #expect(await app.eventually { app.model.partitions != nil })
        #expect(!app.model.cannotListDrives)
        await app.mac.finishChanges()
        await task.value
    }

    @Test("An older list that arrives late does not replace a newer one")
    func lateList() async {
        let app = await TestApp()
        await app.go(to: .start)
        await app.during("list drives", { await app.model.refresh() }) {
            await app.mac.set { $0.pausePoint = nil; $0.connected = [.ssd] }
            await app.model.followPartitions()
            #expect(app.model.partitions?.entries.count == 1)
        }
        #expect(app.model.partitions?.entries.count == 1)
        #expect(!app.model.isRefreshing)
    }

    @Test("No refresh while copying or writing", arguments: ["copy", "write"])
    func noRefresh(during call: String) async {
        let app = await TestApp()
        await app.go(to: call == "copy" ? .start : .review)
        await app.during(call, { if call == "copy" { await app.model.copy() } else { await app.model.write() } }) {
            #expect(!app.model.canRefresh)
            await app.mac.set { $0.connected = [.ssd] }
            await app.model.refresh()
            #expect(app.model.partitions?.entries.count == 2)
        }
        #expect(app.model.canRefresh)
    }

    @Test("Shows only the backups of the selected drive, newest first, and the size of all")
    func backups() async {
        let app = await TestApp()
        await app.mac.set { $0.saved = [.sample(), .sample(of: .usb, id: "usb")] }
        await app.go(to: .start)
        #expect(app.model.backups.map(\.id) == ["old"])
        #expect(app.model.totalBackupSize == 400)
        app.model.select(EFIPartition.usb.id)
        await app.model.reloadBackups()
        #expect(app.model.backups.map(\.id) == ["usb"])
    }

    @Test("Choosing another drive ends the current work, but not while something is running")
    func selectDuringWork() async {
        let app = await TestApp()
        await app.go(to: .edited)
        app.model.select(EFIPartition.usb.id)
        #expect(app.model.screen == .start)
        app.model.select(EFIPartition.ssd.id)
        await app.during("copy", { await app.model.copy() }) {
            app.model.select(EFIPartition.usb.id)
            #expect(app.model.selection == EFIPartition.ssd.id)
        }
    }

    @Test("A drive that disappears during the work stays selected until the work is over")
    func disappears() async {
        let app = await TestApp()
        await app.go(to: .review)
        await app.mac.set { $0.connected = [.usb] }
        await app.model.followPartitions()
        #expect(app.model.selection == EFIPartition.ssd.id)
        #expect(app.model.step == .review)
        await app.model.write()
        #expect(app.model.step == .review)
        #expect(app.model.message?.contains("not connected") == true)
        app.model.discard()
        #expect(app.model.selection == EFIPartition.usb.id)
    }
}

@MainActor
@Suite("T4.3 Copy and recognize")
struct CopyModelTests {
    private func identified(_ app: TestApp) -> AppModel.Identified? {
        if case .identified(let identified) = app.model.screen { identified } else { nil }
    }

    @Test("Shows what is happening while copying")
    func stages() async {
        let app = await TestApp()
        await app.go(to: .start)
        await app.during("copy", { await app.model.copy() }) { #expect(app.model.screen == .copying(.reading)) }
        #expect(identified(app)?.readiness == .ready(OpenCoreBuild(version: OpenCoreVersion("1.0.8")!, type: .release)))
        #expect(app.model.backups.map(\.id) == ["draft"])
    }

    @Test("A failed copy goes back to the start and says why", arguments: [
        (CopyFailure.notEnoughDiskSpace, "There is not enough free space on this Mac."),
        (.unstableReads, "The drive gave different data each time it was read. Check the drive and its connection."),
        (.other("cannot read /dev/rdisk0s1"), "The EFI could not be copied: cannot read /dev/rdisk0s1"),
    ])
    func failure(failure: CopyFailure, message: String) async {
        let app = await TestApp()
        await app.mac.set { $0.copyFailure = failure }
        await app.go(to: .identified)
        #expect(app.model.screen == .start)
        #expect(app.model.message == message)
        #expect(app.model.backups.isEmpty)
    }

    @Test("Closing the password dialog is not an error")
    func cancelled() async {
        let app = await TestApp()
        await app.mac.set { $0.copyFailure = .cancelled }
        await app.go(to: .identified)
        #expect(app.model.screen == .start)
        #expect(app.model.message == nil)
    }

    @Test("Without the right ocvalidate there is no way on", arguments: ["not recognized", "no OpenCore", "offline"])
    func blocked(problem: String) async {
        let app = await TestApp()
        await app.mac.set {
            switch problem {
            case "not recognized": $0.efi["OpenCore.efi"] = "77"
            case "no OpenCore": $0.efi = [:]
            default: $0.downloadFailure = .offline
            }
        }
        await app.go(to: .identified)
        #expect(identified(app) != nil)
        #expect(identified(app)?.canContinue == false)
        await app.model.continueToEdit()
        #expect(app.model.step == .copy)
        #expect(app.model.backups.count == 1, "the backup is kept")
    }

    @Test("Try again looks for new releases if the version was not recognized")
    func newRelease() async {
        let app = await TestApp()
        await app.mac.set { $0.efi["OpenCore.efi"] = "a9"; $0.newReleases = [.v109] }
        await app.go(to: .identified)
        #expect(identified(app)?.readiness == .notRecognized)
        #expect(await !app.mac.calls.contains("look for new releases"))
        await app.model.tryAgain()
        #expect(identified(app)?.readiness == .ready(OpenCoreBuild(version: OpenCoreVersion("1.0.9")!, type: .release)))
    }

    @Test("Try again after the download failed downloads again, without looking for releases")
    func downloadAgain() async {
        let app = await TestApp()
        await app.mac.set { $0.downloadFailure = .offline }
        await app.go(to: .identified)
        await app.mac.set { $0.downloadFailure = nil }
        await app.model.tryAgain()
        #expect(identified(app)?.canContinue == true)
        #expect(await !app.mac.calls.contains("look for new releases"))
    }

    @Test("When looking for new releases fails, the answer stays and the reason is shown")
    func updateFails() async {
        let app = await TestApp()
        await app.mac.set { $0.efi["OpenCore.efi"] = "77"; $0.downloadFailure = .offline }
        await app.go(to: .identified)
        await app.model.tryAgain()
        #expect(identified(app)?.readiness == .notRecognized)
        #expect(app.model.message == "There is no internet connection. Connect this Mac to the internet and try again.")
    }

    @Test("Shows that ocvalidate is being downloaded, and can be left")
    func downloading() async {
        let app = await TestApp()
        await app.go(to: .start)
        await app.during("download", { await app.model.copy() }) {
            guard case .identifying = app.model.screen else { Issue.record("\(app.model.screen)"); return }
            app.model.discard()
        }
        #expect(app.model.screen == .start)
    }
}

@MainActor
@Suite("T4.4 Edit")
struct EditModelTests {
    private func editing(_ app: TestApp) -> AppModel.Editing? {
        if case .editing(let editing) = app.model.screen { editing } else { nil }
    }

    @Test("The folder is remembered and read right away the next time")
    func remembers() async {
        let app = await TestApp()
        await app.go(to: .folder)
        #expect(editing(app)?.folder == nil)
        await app.model.chooseFolder(TestApp.folder)
        app.model.discard()
        await app.model.copy()
        await app.model.continueToEdit()
        #expect(editing(app)?.folder == TestApp.folder)
        #expect(editing(app)?.edit != nil)
    }

    @Test("A folder that cannot be used is not remembered", arguments: [
        (UnreadableFolder.Reason.noConfigPlist, "There is no config.plist in this folder. Choose the folder that contains it."),
        (.problem(.emptyFile(EFIPath("config.plist"))), "config.plist is empty. Replace it in your folder with a new copy from its original download, then choose Reload."),
    ])
    func unusable(reason: UnreadableFolder.Reason, message: String) async {
        let app = await TestApp()
        await app.mac.set { $0.unreadableFolder = UnreadableFolder(reason) }
        await app.go(to: .edited)
        #expect(editing(app)?.failure == message)
        #expect(!app.model.canReview)
        #expect(await app.mac.lastFolder == nil)
    }

    @Test("Review opens only without problems, and says how many there are")
    func problems() async {
        let app = await TestApp()
        await app.mac.set { $0.messages = ["Bad key", "Another one"] }
        await app.go(to: .edited)
        #expect(!app.model.canReview)
        #expect(app.model.reviewHint == "Fix 2 problems to continue")
        app.model.review()
        #expect(app.model.step == .edit)
        await app.mac.set { $0.messages = [] }
        await app.model.reload()
        #expect(app.model.canReview)
        #expect(app.model.reviewHint == "2 changes")
    }

    @Test("Without any change there is nothing to review")
    func noChanges() async {
        let app = await TestApp()
        await app.mac.set { $0.folderFiles = [:]; $0.folderFiles["config.plist"] = "1" }
        await app.go(to: .edited)
        #expect(!app.model.canReview)
        #expect(app.model.reviewHint == "No changes")
    }

    @Test("A check that could not run is named")
    func notRun() async {
        let app = await TestApp()
        await app.mac.set { $0.validatorFails = true }
        await app.go(to: .edited)
        #expect(!app.model.canReview)
        #expect(app.model.reviewHint == "Some checks could not run")
    }

    @Test("The working copy is deleted when the work ends without a write", arguments: ["discard", "other drive", "done after a rollback", "restore"])
    func workingCopy(end: String) async {
        let app = await TestApp()
        await app.mac.set { $0.saved = [.sample()]; $0.outcome = end == "restore" ? .restored : .rolledBack }
        await app.go(to: end == "done after a rollback" ? .written : .edited)
        await app.mac.clearCalls()
        switch end {
        case "discard": app.model.discard()
        case "other drive": app.model.select(EFIPartition.usb.id)
        case "restore":
            await app.model.askToRestore(.sample())
            await app.model.restore()
        default: app.model.done()
        }
        await app.model.cleanUp?.value
        // A restore has a working copy of its own.
        #expect(await app.mac.calls.filter { $0 == "delete working copy" }.count == (end == "restore" ? 2 : 1))
    }

    @Test("Drafts and working copies that were left behind are deleted at the next start")
    func leftovers() async {
        let app = await TestApp()
        await app.mac.set { $0.saved = [.sample(), .sample(of: .usb, id: "usb")] }
        await app.model.launch()
        #expect(await app.mac.calls == ["remove forgotten drafts", "delete working copy", "delete working copy"])
    }

    @Test("Discarding while the folder is being read deletes the working copy afterwards")
    func discardWhileReading() async {
        let app = await TestApp()
        await app.go(to: .folder)
        await app.during("read folder", { await app.model.chooseFolder(TestApp.folder) }) { app.model.discard() }
        #expect(await app.mac.calls.last == "delete working copy")
    }

    @Test("A backup cannot be opened while its answer would make another one get lost")
    func restoreWhileReading() async {
        let app = await TestApp()
        await app.mac.set { $0.saved = [.sample()] }
        await app.go(to: .start)
        await app.during("download", { await app.model.copy() }) {
            #expect(!app.model.canAskToRestore)
            await app.model.askToRestore(.sample())
        }
        await app.model.continueToEdit()
        await app.during("read folder", { await app.model.chooseFolder(TestApp.folder) }) {
            #expect(!app.model.canAskToRestore)
            await app.model.askToRestore(.sample())
        }
        #expect(app.model.canReview)
        #expect(app.model.canAskToRestore)
    }

    @Test("When a reload fails, the earlier result is gone")
    func reloadFails() async {
        let app = await TestApp()
        await app.go(to: .edited)
        await app.mac.set { $0.unreadableFolder = UnreadableFolder(.noConfigPlist) }
        await app.model.reload()
        #expect(editing(app)?.edit == nil)
        #expect(!app.model.canReview)
    }
}

@MainActor
@Suite("T4.6 Write")
struct WriteModelTests {
    private func finished(_ app: TestApp) -> AppModel.Finished? {
        if case .finished(let finished) = app.model.screen { finished } else { nil }
    }

    @Test("While writing, the app cannot be closed and nothing else can be started")
    func busy() async {
        let app = await TestApp()
        await app.go(to: .review)
        #expect(app.model.canClose)
        await app.during("write", { await app.model.write() }) {
            guard case .writing(let writing) = app.model.screen else { Issue.record("\(app.model.screen)"); return }
            #expect(writing.phase == .writing)
            #expect(!app.model.canClose)
            app.model.discard()
            app.model.done()
            app.model.select(EFIPartition.usb.id)
            await app.model.askToRestore(.sample())
            #expect(app.model.step == .write)
            #expect(app.model.selection == EFIPartition.ssd.id)
        }
        #expect(finished(app)?.outcome == .written)
        #expect(app.model.canClose)
    }

    @Test("Closing the password dialog goes back to Review")
    func cancelled() async {
        let app = await TestApp()
        await app.mac.set { $0.outcome = .notWritten(.cancelled) }
        await app.go(to: .written)
        #expect(app.model.step == .review)
        #expect(app.model.message == nil)
        await app.mac.set { $0.outcome = .written }
        await app.model.write()
        #expect(finished(app)?.outcome == .written)
    }

    @Test("After a rollback the edit is still there")
    func rolledBack() async {
        let app = await TestApp()
        await app.mac.set { $0.outcome = .rolledBack }
        await app.go(to: .written)
        #expect(finished(app)?.canGoBackToEdit == true)
        app.model.backToEdit()
        #expect(app.model.step == .edit)
        #expect(app.model.canReview)
    }

    @Test("If the EFI has changed, only a new copy helps")
    func changed() async {
        let app = await TestApp()
        await app.mac.set { $0.outcome = .notWritten(.changed) }
        await app.go(to: .written)
        #expect(finished(app)?.canGoBackToEdit == false)
        app.model.backToEdit()
        #expect(finished(app) != nil)
        app.model.done()
        #expect(app.model.screen == .start)
    }

    @Test("A damaged EFI: the screen stays until a restore succeeds", arguments: [WriteOutcome.damaged, .interrupted])
    func damaged(outcome: WriteOutcome) async {
        let app = await TestApp()
        await app.mac.set { $0.outcome = outcome }
        await app.go(to: .written)
        app.model.done()
        app.model.discard()
        app.model.backToEdit()
        app.model.select(EFIPartition.usb.id)
        #expect(finished(app)?.outcome == outcome)

        await app.model.repair()   // fails the same way
        #expect(finished(app)?.outcome == outcome)
        await app.mac.set { $0.outcome = .notWritten(.cancelled) }
        await app.model.repair()
        #expect(finished(app)?.outcome == outcome, "closing the password dialog does not repair anything")
        #expect(app.model.message == nil)
        await app.mac.set { $0.outcome = .notWritten(.blocked) }
        await app.model.repair()
        #expect(finished(app)?.outcome == outcome, "nothing was written, so nothing is repaired")
        #expect(app.model.message == "macOS did not allow the write")

        await app.mac.set { $0.outcome = .restored }
        await app.model.repair()
        #expect(finished(app)?.outcome == .restored)
        app.model.done()
        #expect(app.model.screen == .start)
    }

    @Test("Another backup can be chosen for the repair, and changing one's mind leads back to the warning")
    func otherBackup() async {
        let app = await TestApp()
        await app.mac.set { $0.outcome = .damaged; $0.saved = [.sample(id: "older")] }
        await app.go(to: .written)
        await app.model.askToRestore(.sample(id: "older"))
        app.model.cancelRestore()
        #expect(finished(app)?.outcome == .damaged)
        await app.model.askToRestore(.sample(id: "older"))
        await app.mac.set { $0.outcome = .restored }
        await app.model.restore()
        #expect(finished(app)?.outcome == .restored)
        #expect(await app.mac.calls.contains("restore older to disk0s1"))
    }

    @Test("While choosing a backup for the repair, the warning cannot be left either")
    func otherDriveDuringRepair() async {
        let app = await TestApp()
        await app.mac.set { $0.outcome = .damaged; $0.saved = [.sample(id: "older")] }
        await app.go(to: .written)
        await app.model.askToRestore(.sample(id: "older"))
        #expect(!app.model.canChooseDrive)
        app.model.select(EFIPartition.usb.id)
        #expect(app.model.selection == EFIPartition.ssd.id)
        app.model.cancelRestore()
        #expect(finished(app)?.outcome == .damaged)
    }

    @Test("A damaged drive is selected as soon as it is connected again")
    func reconnect() async {
        let app = await TestApp()
        await app.mac.set {
            $0.pending = PendingWrite(backup: .sample(of: .usb), kind: .edit, damage: .damaged)
            $0.connected = [.ssd]
            $0.saved = [.sample(), .sample(of: .usb, id: "usb")]
        }
        await app.go(to: .start)
        #expect(finished(app)?.outcome == .damaged)
        #expect(app.model.selection == EFIPartition.ssd.id)
        // A backup of another drive does not repair this one.
        await app.model.askToRestore(.sample())
        guard case .askingToRestore(let question) = app.model.screen else { Issue.record("\(app.model.screen)"); return }
        #expect(question.scope != .repair)
        app.model.cancelRestore()

        await app.mac.set { $0.connected = [.ssd, .usb] }
        await app.model.followPartitions()
        #expect(app.model.selection == EFIPartition.usb.id)
        #expect(app.model.backups.map(\.id) == ["usb"])
    }

    @Test("A damaged drive that is gone can be given up")
    func giveUp() async {
        let app = await TestApp()
        await app.mac.set { $0.outcome = .damaged }
        await app.go(to: .written)
        #expect(!app.model.canGiveUpDrive)
        await app.model.giveUpDrive()
        #expect(finished(app)?.outcome == .damaged)
        await app.mac.set { $0.connected = [.usb] }
        await app.model.followPartitions()
        #expect(app.model.canGiveUpDrive)
        await app.model.giveUpDrive()
        #expect(app.model.screen == .start)
        #expect(app.model.selection == EFIPartition.usb.id)
        #expect(await app.mac.pending == nil)
    }

    @Test("A write that was running when the app quit is followed to its end")
    func resume() async {
        let app = await TestApp()
        await app.mac.set { $0.pending = PendingWrite(backup: .sample(), kind: .edit); $0.statuses = [.running(.verifying), .finished(.written)] }
        await app.during("status", { await app.model.launch() }) {
            #expect(!app.model.canClose)
        }
        #expect(finished(app)?.outcome == .written)
        #expect(finished(app)?.wasResumed == true)
        #expect(finished(app)?.canGoBackToEdit == false)
    }

    @Test("The drive of an earlier write is the one that is selected")
    func resumeSelects() async {
        let app = await TestApp()
        await app.mac.set { $0.pending = PendingWrite(backup: .sample(of: .usb), kind: .edit); $0.statuses = [.cutOff] }
        await app.go(to: .start)
        #expect(app.model.selection == EFIPartition.usb.id)
    }

    @Test("Closing the app is refused while writing, with the reason")
    func close() async {
        let app = await TestApp()
        await app.go(to: .review)
        #expect(app.model.askToClose())
        #expect(app.model.message == nil)
        await app.during("write", { await app.model.write() }) {
            #expect(!app.model.askToClose())
            #expect(app.model.message == "Wait until the write has finished before you close the app.")
            #expect(app.model.hasMessage)
            app.model.hasMessage = false
            #expect(app.model.message == nil)
        }
    }

    @Test("After a power failure during the write, the app opens with the warning")
    func powerFailure() async {
        let app = await TestApp()
        await app.mac.set { $0.pending = PendingWrite(backup: .sample(), kind: .edit); $0.statuses = [.cutOff] }
        await app.go(to: .start)
        #expect(finished(app)?.outcome == .interrupted)
        await app.mac.set { $0.outcome = .restored }
        await app.model.repair()
        #expect(finished(app)?.outcome == .restored)
    }

    @Test("The log can be read afterwards")
    func log() async {
        let app = await TestApp()
        await app.go(to: .written)
        #expect(await app.model.log() == "log of draft")
    }
}

@MainActor
@Suite("T4.7 Backups")
struct BackupModelTests {
    let app: TestApp

    init() async {
        app = await TestApp()
        await app.mac.set { $0.saved = [.sample()] }
        await app.go(to: .start)
        await app.mac.clearCalls()
    }

    private var asking: AppModel.RestoreQuestion? {
        if case .askingToRestore(let question) = app.model.screen { question } else { nil }
    }

    @Test("Before restoring, the backup is checked and its OpenCore is named")
    func ask() async {
        await app.model.askToRestore(.sample())
        #expect(asking?.canRestore == true)
        #expect(asking?.openCore == .identified(OpenCoreBuild(version: OpenCoreVersion("1.0.8")!, type: .release)))
        #expect(await app.mac.calls.isEmpty)
        app.model.cancelRestore()
        #expect(app.model.screen == .start)
    }

    @Test("The question tells when the whole partition will be restored, whatever led to it")
    func damagedWithoutWarning() async {
        await app.mac.set { $0.pending = PendingWrite(backup: .sample(), kind: .edit, damage: .damaged) }
        #expect(app.model.screen == .start)
        await app.model.askToRestore(.sample())
        #expect(asking?.scope == .repair)
        #expect(asking?.canRestore == true)
    }

    @Test("A changed backup, or a drive that is gone, cannot be restored")
    func unusable() async {
        await app.mac.set { $0.backupDigest = FileDigest("ffff") }
        await app.model.askToRestore(.sample())
        #expect(asking?.canRestore == false)
        #expect(asking?.problem == "This backup file has changed since it was made, so it cannot be used.")
        await app.model.restore()
        #expect(asking != nil)
        #expect(await app.mac.calls.isEmpty)
    }

    @Test("Restoring backs up the current EFI first, replaces EFI/OC, then says how it ended")
    func restore() async {
        await app.model.askToRestore(.sample())
        #expect(asking?.scope == .openCore)
        await app.during("write", { await app.model.restore() }) { #expect(!app.model.canClose) }
        guard case .finished(let finished) = app.model.screen else { Issue.record("\(app.model.screen)"); return }
        #expect(finished.outcome == .restored)
        #expect(finished.writing.kind == .restoreOpenCore)
        #expect(app.model.step == nil)
        #expect(app.model.backups.map(\.id).sorted() == ["draft", "old"])
        #expect(await app.model.log() == "log of draft", "the write belongs to the backup made right before it")
    }

    @Test("If more than EFI/OC is damaged, it asks before the whole partition is restored")
    func wholePartition() async {
        await app.mac.set { $0.fileSystemMessage = "bad chain" }
        await app.model.askToRestore(.sample())
        await app.model.restore()
        guard case .wholePartition(let damaged)? = asking?.scope else { Issue.record("\(app.model.screen)"); return }
        #expect(damaged.finding == .fileSystem)
        #expect(asking?.canRestore == true)
        #expect(app.model.message == nil)
        #expect(await !app.mac.calls.contains { $0.hasPrefix("write") || $0.hasPrefix("restore") })
        #expect(app.model.reasonNotToDelete(app.model.backups.first { $0.id == "draft" }!) != nil)

        await app.mac.set { $0.outcome = .restored }
        await app.model.restore()
        guard case .finished(let finished) = app.model.screen else { Issue.record("\(app.model.screen)"); return }
        #expect(finished.outcome == .restored)
        #expect(finished.writing.kind == .restore)
        #expect(await app.mac.calls.contains("restore old to disk0s1"))
        #expect(await app.mac.calls.filter { $0.hasPrefix("copy") }.count == 1)
    }

    @Test("The whole partition is not restored if the person changes their mind")
    func notWholePartition() async {
        await app.mac.set { $0.efiUnreadable = true }
        await app.model.askToRestore(.sample())
        await app.model.restore()
        app.model.cancelRestore()
        #expect(app.model.screen == .start)
        #expect(await !app.mac.calls.contains { $0.hasPrefix("write") || $0.hasPrefix("restore") })
    }

    @Test("When there is nothing to restore, it says so and stays at the question")
    func same() async {
        await app.mac.set { $0.efi = $0.backupFiles["old"]! }
        await app.model.askToRestore(.sample())
        await app.model.restore()
        #expect(asking != nil)
        #expect(app.model.message == "EFI/OC is already the same as in this backup. Nothing was written.")
    }

    @Test("Closing the password dialog leads back to the question")
    func cancelled() async {
        await app.mac.set { $0.outcome = .notWritten(.cancelled) }
        await app.model.askToRestore(.sample())
        await app.model.restore()
        #expect(asking != nil)
        await app.mac.set { $0.copyFailure = .cancelled }
        await app.model.restore()
        #expect(asking != nil)
        #expect(app.model.message == nil)
    }

    @Test("Changing one's mind leads back to the edit")
    func backToEdit() async {
        await app.model.copy()
        await app.model.continueToEdit()
        await app.model.chooseFolder(TestApp.folder)
        await app.model.askToRestore(.sample())
        app.model.cancelRestore()
        #expect(app.model.step == .edit)
        #expect(app.model.canReview)
    }

    @Test("Only the backup that the current work started from is called that, not one that is being restored")
    func notes() async {
        await app.model.mark(.sample(), knownGood: true)
        let good = app.model.backups[0]
        await app.model.askToRestore(good)
        #expect(app.model.note(for: good) == "Known good")
        app.model.cancelRestore()

        await app.model.copy()
        let before = app.model.backupInUse!
        #expect(app.model.note(for: before) == "Before the current work")
        await app.model.askToRestore(good)
        #expect(app.model.note(for: before) == "Before the current work", "going back is still possible")
        #expect(app.model.note(for: good) == "Known good")

        await app.during("write", { await app.model.restore() }) { #expect(app.model.note(for: good) == "Known good") }
        #expect(app.model.note(for: good) == "Known good")
    }

    @Test("A known good backup, and the one in use, cannot be deleted")
    func delete() async {
        await app.model.mark(.sample(), knownGood: true)
        #expect(app.model.backups.first?.isKnownGood == true)
        #expect(app.model.reasonNotToDelete(app.model.backups[0]) == "Remove the Known Good mark first.")
        await app.model.delete(app.model.backups[0])
        #expect(app.model.backups.count == 1)

        await app.model.mark(app.model.backups[0], knownGood: false)
        await app.model.copy()
        let inUse = app.model.backups.first { $0.id == "draft" }!
        #expect(app.model.reasonNotToDelete(inUse) == "You are working with this backup.")
        await app.model.delete(inUse)
        #expect(app.model.backups.count == 2)

        let old = app.model.backups.first { $0.id == "old" }!
        await app.model.askToRestore(old)
        #expect(app.model.reasonNotToDelete(old) != nil)
        #expect(app.model.reasonNotToDelete(inUse) != nil, "still needed after going back")
        app.model.cancelRestore()
        #expect(app.model.reasonNotToDelete(old) == nil)
        await app.model.delete(old)
        #expect(app.model.backups.map(\.id) == ["draft"])
    }

    @Test("An export is compared, and says how it went")
    func export() async {
        await app.during("export", { await app.model.export(.sample(), to: FolderPath("/Volumes/USB")) }) {
            #expect(app.model.note(for: .sample()) == "Exporting…")
            #expect(!app.model.canExport)
            #expect(app.model.reasonNotToDelete(.sample()) == "This backup is being exported.")
            #expect(!app.model.askToClose())
            #expect(app.model.message == "Wait until the export has finished before you close the app.")
        }
        #expect(app.model.note(for: .sample()) == nil)
        #expect(app.model.canExport)
        #expect(app.model.message == "The backup was exported and compared with the original. If it is on another drive, eject that drive in Finder before you unplug it.")
        await app.mac.set { $0.exportDigest = FileDigest("ffff") }
        await app.model.export(.sample(), to: FolderPath("/Volumes/USB"))
        #expect(app.model.message == "The exported copy is not the same as the backup. Try again, or choose another drive.")
    }
}

@MainActor
@Suite("T4.11 The record of the last write cannot be read")
struct UnreadableRecordTests {
    let app: TestApp

    init() async {
        app = await TestApp()
        await app.mac.set { $0.recordIsUnreadable = true; $0.saved = [.sample(), .sample(of: .usb, id: "usb")] }
        await app.go(to: .start)
    }

    @Test("It asks, and the person can look at the backups of each drive")
    func asks() async {
        #expect(app.model.screen == .unsettled)
        #expect(app.model.message == nil)
        #expect(app.model.backups.map(\.id) == ["old"])
        await app.model.copy()
        app.model.select(EFIPartition.usb.id)
        await app.model.reloadBackups()
        #expect(app.model.screen == .unsettled)
        #expect(app.model.backups.map(\.id) == ["usb"])
    }

    @Test("Ignoring it leads to the start")
    func ignore() async {
        await app.model.ignoreUnreadableRecord()
        #expect(app.model.screen == .start)
        #expect(await !app.mac.recordIsUnreadable)
    }

    @Test("Restoring a backup restores the whole partition and settles it")
    func restore() async {
        await app.mac.set { $0.outcome = .restored }
        await app.model.askToRestore(.sample())
        guard case .askingToRestore(let question) = app.model.screen else { Issue.record("\(app.model.screen)"); return }
        #expect(question.scope == .repair)
        await app.model.restore()
        guard case .finished(let finished) = app.model.screen else { Issue.record("\(app.model.screen)"); return }
        #expect(finished.outcome == .restored)
        #expect(await app.mac.calls.contains("restore old to disk0s1"))
        app.model.done()
        #expect(app.model.screen == .start)
        #expect(await app.mac.pending == nil)
    }

    @Test("Changing one's mind before the restore leads back to the question")
    func cancel() async {
        await app.model.askToRestore(.sample())
        app.model.cancelRestore()
        #expect(app.model.screen == .unsettled)
    }

    @Test("Choosing another drive before the restore leads back to the question too")
    func otherDrive() async {
        await app.model.askToRestore(.sample())
        app.model.select(EFIPartition.usb.id)
        await app.model.reloadBackups()
        #expect(app.model.screen == .unsettled)
        #expect(app.model.backups.map(\.id) == ["usb"])
    }

    @Test("After a restore that did not happen, the drive that was chosen is the one to repair")
    func cancelledRestore() async {
        await app.mac.set { $0.outcome = .notWritten(.cancelled) }
        await app.model.askToRestore(.sample())
        await app.model.restore()
        app.model.cancelRestore()
        guard case .finished(let finished) = app.model.screen else { Issue.record("\(app.model.screen)"); return }
        #expect(finished.outcome == .interrupted)
        #expect(finished.partition == EFIPartition.ssd.id)
    }
}
