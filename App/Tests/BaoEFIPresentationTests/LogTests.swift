import BaoEFIApplication
import BaoEFIDomain
@testable import BaoEFIPresentation
@testable import BaoEFITestSupport
import Testing

@MainActor
private extension TestApp {
    /// Oldest first.
    var log: [LogEvent] { model.events.rows().reversed().map(\.entry.event) }
    var lines: [String] { log.map { "\($0.level.rawValue) \($0.area.rawValue): \($0.text)" } }
    /// Everything that gets into the file.
    var everything: String { log.map { ([$0.text] + $0.details).joined(separator: "\n") }.joined(separator: "\n") }
}

@MainActor
@Suite("T8.2 What the app logs")
struct EventTests {
    @Test("The whole way")
    func wholeWay() async throws {
        let app = await TestApp()
        await app.go(to: .written)
        #expect(app.lines == [
            "INFO Drives: Found 2 EFI partitions: disk0s1, disk4s1",
            "INFO Copy: disk0s1: copy started",
            "INFO Copy: disk0s1: copied, both reads are the same",
            "INFO OpenCore: Found OpenCore 1.0.8 RELEASE, ocvalidate is ready",
            "INFO Edit: Folder read: 2 changes",
            "INFO Checks: All checks passed",
            "INFO Write: disk0s1: write started",
            "INFO Write: disk0s1: Written and verified",
        ])
        try #require(app.log.count == 8)
        #expect(app.log[0].details == ["disk0s1: Internal SSD, internal", "disk4s1: USB Drive, USB"])
        #expect(app.log[4].details.starts(with: ["/Users/me/OC", "Replace config.plist", "Update Kexts/Lilu.kext"]))
        #expect(app.log.map(\.backup) == [nil, nil, "draft", nil, nil, nil, "draft", "draft"])
    }

    @Test("How a write ended", arguments: [
        (WriteOutcome.notWritten(.cancelled), LogEvent.Level.info), (.notWritten(.changed), .error), (.notWritten(.refused("Why.")), .error),
        (.rolledBack, .error), (.damaged, .error), (.interrupted, .error),
    ])
    func outcome(outcome: WriteOutcome, level: LogEvent.Level) async throws {
        let app = await TestApp()
        await app.mac.set { $0.outcome = outcome }
        await app.go(to: .written)
        let last = try #require(app.log.last)
        #expect(last.level == level)
        #expect(last.area == .write)
        #expect(last.text == "disk0s1: \(Texts.title(of: outcome, .edit))")
        #expect(last.details.isEmpty == (level == .info))
        if outcome == .notWritten(.refused("Why.")) { #expect(last.details == ["Nothing was written. Why."]) }
    }

    @Test("A copy that failed leaves a trace, a closed password dialog is not an error")
    func copyFails() async {
        let app = await TestApp()
        await app.go(to: .start)
        await app.mac.set { $0.copyFailure = .unstableReads }
        await app.model.copy()
        #expect(app.lines.last == "ERROR Copy: disk0s1: copy: failed")
        #expect(app.log.last?.details == [app.model.message ?? ""])
        await app.mac.set { $0.copyFailure = .cancelled }
        await app.model.copy()
        #expect(app.lines.last == "INFO Copy: disk0s1: copy: cancelled")
    }

    @Test("A download that failed, and OpenCore that is not known")
    func openCore() async {
        let offline = await TestApp()
        await offline.mac.set { $0.downloadFailure = .offline }
        await offline.go(to: .identified)
        #expect(offline.lines.last == "ERROR OpenCore: ocvalidate 1.0.8 could not be downloaded")
        #expect(offline.log.last?.details == [Texts.text(for: .offline)])
        let unknown = await TestApp()
        await unknown.mac.set { $0.efi["OpenCore.efi"] = "77" }
        await unknown.go(to: .identified)
        #expect(unknown.lines.last == "WARN OpenCore: OpenCore not recognized")
    }

    @Test("Problems that the checks found, and a folder that cannot be read")
    func problems() async {
        let app = await TestApp()
        await app.mac.set { $0.messages = ["Lilu.kext is wrong"] }
        await app.go(to: .edited)
        #expect(app.lines.last == "ERROR Checks: 1 problem found")
        #expect(app.log.last?.details == ["ocvalidate: Lilu.kext is wrong"])
        await app.mac.set { $0.unreadableFolder = UnreadableFolder(.noConfigPlist) }
        await app.model.reload()
        #expect(app.lines.last == "ERROR Edit: Reading /Users/me/OC: failed")
        #expect(app.log.last?.details.first?.hasPrefix("There is no config.plist") == true)
    }

    @Test("Restoring, and the backups")
    func restore() async {
        let app = await TestApp()
        await app.mac.set { $0.saved = [.sample(), .sample(id: "good")]; $0.outcome = .written }
        await app.go(to: .start)
        await app.model.askToRestore(.sample())
        await app.model.restore()
        #expect(app.lines.suffix(2) == ["INFO Restore: disk0s1: restore of EFI/OC started", "INFO Restore: disk0s1: EFI/OC restored and verified"])
        app.model.done()
        await app.model.delete(.sample(id: "good"))
        #expect(app.lines.last == "INFO Backups: Deleting a backup: done")
        await app.mac.set { $0.exportDigest = FileDigest("99") }
        await app.model.export(.sample(), to: FolderPath("/Volumes/USB"))
        #expect(app.lines.last == "ERROR Backups: Exporting to /Volumes/USB: failed")
    }

    @Test("A list of drives is logged only when it differs from the last one")
    func drives() async {
        let app = await TestApp()
        await app.go(to: .start)
        await app.model.refresh()
        #expect(app.log.count == 1)
        await app.mac.set { $0.listFails = true }
        await app.model.refresh()
        await app.model.refresh()
        #expect(app.lines.suffix(1) == ["ERROR Drives: The drives could not be listed"])
        #expect(app.log.count == 2)
        await app.mac.set { $0.listFails = false; $0.connected = [.ssd] }
        await app.model.refresh()
        #expect(app.lines.last == "INFO Drives: Found 1 EFI partition: disk0s1")
    }

    @Test("How the write ended that was running when the app quit")
    func resumed() async {
        let app = await TestApp()
        await app.mac.set { $0.pending = PendingWrite(backup: .sample(), kind: .edit); $0.statuses = [.finished(.written)] }
        await app.model.launch()
        #expect(app.lines == ["WARN Write: Looking up how the last write ended", "INFO Write: EFI partition AAAA-1: Written and verified"])
        let unknown = await TestApp()
        await unknown.mac.set { $0.recordIsUnreadable = true }
        await unknown.model.launch()
        #expect(unknown.lines == ["ERROR Write: It is not known how the last write ended"])
    }

    @Test("Nothing connected, and drives that cannot be told apart")
    func unusableDrives() async {
        let none = await TestApp()
        await none.mac.set { $0.connected = [] }
        await none.go(to: .start)
        #expect(none.lines == ["INFO Drives: No EFI partition found"])
        let cloned = await TestApp()
        var clone = EFIPartition.ssd
        clone.device = "disk5s1"
        clone.connection = .other
        await cloned.mac.set { [clone] in $0.connected = [.ssd, clone] }
        await cloned.go(to: .start)
        #expect(cloned.lines == ["WARN Drives: Found 2 EFI partitions: disk0s1, disk5s1"])
        let reason = Texts.reason(for: .sharedID(devices: ["disk0s1", "disk5s1"]))
        #expect(cloned.log.last?.details == ["disk0s1: Internal SSD, internal. \(reason)", "disk5s1: Internal SSD, external. \(reason)"])
    }

    @Test("A copy with problems is a warning, and says how long it took")
    func copyWarnings() async throws {
        let app = await TestApp()
        await app.mac.set { $0.efiUnreadable = true }
        await app.go(to: .start)
        await app.model.copy()
        let event = try #require(app.log.first { $0.area == .copy && $0.backup != nil })
        #expect(event.level == .warning)
        #expect(event.details.dropFirst() == ["The file system of this EFI has errors: Its files cannot be read."])
        #expect(app.lines.last == "ERROR OpenCore: Looking for OpenCore: failed")

        let good = await TestApp()
        await good.go(to: .identified)
        guard case .identified(let identified) = good.model.screen else { Issue.record("\(good.model.screen)"); return }
        #expect(LogEvent.copied(identified.copied, "disk0s1", took: .milliseconds(19_480)).details == ["Took 19.4 s"])
    }

    @Test("An EFI without OpenCore")
    func noOpenCore() async {
        let app = await TestApp()
        await app.mac.set { $0.efi["OpenCore.efi"] = nil }
        await app.go(to: .identified)
        #expect(app.lines.last == "WARN OpenCore: OpenCore not found")
    }

    @Test("A folder that is the same as the EFI, and leaving it")
    func noChanges() async {
        let app = await TestApp()
        await app.mac.set { $0.folderFiles = ["config.plist": "1", "Kexts/Lilu.kext/Contents/Info.plist": "1"] }
        await app.go(to: .edited)
        #expect(app.lines.contains("INFO Edit: Folder read: no changes"))
        app.model.discard()
        #expect(app.lines.last == "INFO Edit: Changes discarded")
    }

    @Test("Where the settings of the drive come from, without their values")
    func settings() async {
        let app = await TestApp()
        await app.mac.set { $0.configs = ["1": .init(rest: "1", values: .with(serials: .mine)), "2": .init(rest: "2", values: .with(target: 65, serials: .others))] }
        await app.go(to: .edited)
        #expect(app.log.first { $0.area == .edit }?.details.suffix(2) == ["Target: kept from the EFI", "Serial numbers: kept from the EFI"])
    }

    @Test("Checks that could not run are not passed")
    func notRun() async {
        let app = await TestApp()
        await app.mac.set { $0.validatorFails = true }
        await app.go(to: .edited)
        #expect(app.lines.last == "WARN Checks: Some checks could not run")
        #expect(app.log.last?.details == ["Could not run: ocvalidate 1.0.8"])
        await app.mac.set { $0.fileSystemMessage = "Bad" }
        await app.model.reload()
        #expect(app.lines.last == "ERROR Checks: 1 problem found")
        #expect(app.log.last?.details.last == "Could not run: ocvalidate 1.0.8")
    }

    @Test("A write that could not begin")
    func writeFails() async {
        let app = await TestApp()
        await app.go(to: .review)
        await app.mac.set { $0.connected = [.usb] }
        await app.model.write()
        #expect(app.lines.last == "ERROR Write: disk0s1: write: failed")
        #expect(app.log.last?.details == [app.model.message ?? ""])
        #expect(app.log.last?.backup == "draft")
    }

    @Test("A restore that could not begin, or that needs more than EFI/OC")
    func restoreFails() async {
        let app = await TestApp()
        await app.mac.set { $0.saved = [.sample()]; $0.backupDigest = FileDigest("99") }
        await app.go(to: .start)
        await app.model.askToRestore(.sample())
        #expect(app.lines.last == "ERROR Restore: Checking a backup: failed")
        app.model.cancelRestore()

        await app.mac.set { $0.backupDigest = FileDigest("0123"); $0.applyFailure = .other("Full") }
        await app.model.askToRestore(.sample())
        await app.model.restore()
        #expect(app.lines.last == "ERROR Restore: disk0s1: restore: failed")
        await app.mac.set { $0.applyFailure = nil; $0.fileSystemMessage = "Bad" }
        await app.model.restore()
        #expect(app.lines.last == "ERROR Restore: disk0s1: nothing was written, the whole partition is damaged")
        #expect(app.log.last?.details == ["The file system has errors"])
        #expect(app.log.last?.backup == "old")
    }

    @Test("Giving up a damaged drive")
    func giveUp() async {
        let app = await TestApp()
        await app.mac.set { $0.outcome = .damaged }
        await app.go(to: .written)
        await app.mac.set { $0.connected = [.usb] }
        await app.model.followPartitions()
        await app.mac.set { $0.connected = [.ssd, .usb] }   // the app has not seen it yet
        await app.model.giveUpDrive()
        #expect(app.lines.last == "ERROR Write: Giving up the drive: failed")
        await app.mac.set { $0.connected = [.usb] }
        await app.model.giveUpDrive()
        #expect(app.lines.contains("WARN Write: A damaged drive that is not connected was given up"))
    }

    @Test("Ignoring the unknown end of a write")
    func ignore() async {
        let app = await TestApp()
        await app.mac.set { $0.recordIsUnreadable = true; $0.storingResultFails = true; $0.record("write disk0s1") }
        await app.model.launch()
        await app.model.ignoreUnreadableRecord()
        #expect(app.lines.last == "ERROR Write: Ignoring the last write: failed")
        await app.mac.set { $0.storingResultFails = false }
        await app.model.ignoreUnreadableRecord()
        #expect(app.lines.last == "WARN Write: The unknown end of the last write was ignored")
    }

    @Test("The end of the last write cannot be stored")
    func launchFails() async {
        let app = await TestApp()
        await app.mac.set {
            $0.pending = PendingWrite(backup: .sample(), kind: .edit); $0.statuses = [.finished(.written)]
            $0.storingResultFails = true; $0.record("write disk0s1")
        }
        await app.model.launch()
        #expect(app.lines.last == "ERROR Write: Looking up the last write: failed")
    }

    @Test("The log names every missing and unused key")
    func keys() async throws {
        let app = await TestApp()
        await app.mac.set {
            $0.findings = [
                .missingKey("DeviceColors", in: "Generic"), .missingKey("Foo", in: "Output"), .missingKey("NVRAM", in: "root"),
                .unusedKey("DeviceColors", in: "Generic"), .unusedKey("Bar", in: "Quirks"),
            ]
        }
        await app.go(to: .edited)
        #expect(try #require(app.log.last { $0.area == .checks }).details == [
            "config.plist lacks 2 keys that OpenCore 1.0.8 expects: DeviceColors, Foo", "config.plist lacks a section that OpenCore 1.0.8 expects: NVRAM",
            "config.plist has 2 keys that OpenCore 1.0.8 does not use: DeviceColors, Bar",
        ])
    }

    /// In a damaged file, a serial number can stand where the name of a key should be.
    @Test("The name of an unused key in PlatformInfo is logged only if the app knows that key")
    func unusedKeyInPlatformInfo() async throws {
        for section in ["Generic", "PlatformInfo", "Memory", "SMBIOS"] {
            let app = await TestApp()
            await app.mac.set { $0.findings = [.unusedKey("C02TESTTEST1", in: section)] }
            await app.go(to: .edited)
            #expect(!app.everything.contains("C02TESTTEST1"), "\(section)")
            #expect(app.log.contains { $0.details == ["config.plist has a key that OpenCore 1.0.8 does not use: one in PlatformInfo"] })
        }
    }

    /// US-14. ocvalidate is the only one whose words the app does not choose.
    @Test("No serial number ever gets into the log")
    func serials() async {
        // As in `SerialNumbers` of FakeMac, which does not give them away either.
        let values = [
            "C02TESTTESTTEST01", "C02TESTTEST1", "11111111-2222-4333-8444-555555555555", "M0000000000000001", "W00000000001",
            "C02OTHEROTHEROT02", "C02OTHEROTH2", "66666666-7777-4888-9999-000000000000",
        ]
        for onEFI in [SerialNumbers.mine, .sample, .others] {
            for inFolder in [SerialNumbers.mine, .sample, .others] {
                let app = await TestApp()
                await app.mac.set {
                    $0.configs = ["1": .init(rest: "1", values: .with(serials: onEFI)), "2": .init(rest: "2", values: .with(target: 65, serials: inFolder))]
                    $0.messages = [
                        "PlatformInfo->Generic->MLB has a borked value: C02TESTTESTTEST01", "SystemSerialNumber C02TESTTEST1 is wrong",
                        "PlatformInfo is wrong: C02TESTTEST1",
                        "SystemUUID 11111111-2222-4333-8444-555555555555 is wrong",
                    ]
                    $0.findings = [.missingKey("MLB", in: "Generic")]
                }
                await app.go(to: .written)
                #expect(app.log.contains { $0.area == .checks && $0.level == .error })
                for value in values { #expect(!app.everything.contains(value)) }
            }
        }
    }
}

@MainActor
@Suite("T8.3 The log window")
struct LogBookTests {
    private func entry(_ event: LogEvent, _ time: Int = 1) -> LogEntry { LogEntry(time: Timestamp(secondsSince1970: time), event: event) }

    private func book() async -> LogBook {
        let book = LogBook(FakeLog(old: [
            entry(LogEvent(.error, .checks, "1 problem found", details: ["Lilu.kext is empty"])), entry(LogEvent(.warning, .openCore, "OpenCore not found")),
        ]))
        book.add(LogEvent(.copy, "disk0s1: copied"))
        await book.load()
        return book
    }

    @Test("The newest comes first, the ones from before below")
    func order() async {
        let book = await book()
        #expect(book.rows().map(\.entry.event.text) == ["disk0s1: copied", "OpenCore not found", "1 problem found"])
    }

    @Test("A row keeps its identity when something is added or the window opens again, so the selection stays")
    func identity() async {
        let book = await book(), before = book.rows()
        book.add(LogEvent(.app, "new"))
        await book.load()
        #expect(Array(book.rows().dropFirst()) == before)
        #expect(Set(book.rows().map(\.id)).count == 4)
    }

    @Test("Nor when the earlier ones are read after something was added")
    func identityBeforeLoad() async throws {
        let book = LogBook(FakeLog(old: [entry(LogEvent(.app, "old"))]))
        book.add(LogEvent(.app, "new"))
        let before = try #require(book.rows().first)
        await book.load()
        #expect(book.rows().count == 2)
        #expect(book.rows().first == before)
    }

    @Test("Warnings include the errors", arguments: [(LogBook.Filter.all, 3), (.warnings, 2), (.errors, 1)])
    func filter(filter: LogBook.Filter, count: Int) async {
        #expect(await book().rows(filter).count == count)
    }

    @Test("The search looks at everything that the window shows", arguments: [("LILU", 1), ("opencore", 1), ("Checks", 1), ("disk0s1", 1), ("nothing", 0), ("", 3)])
    func search(text: String, count: Int) async {
        #expect(await book().rows(matching: text).count == count)
    }

    @Test("The steps of a write, also after its backup was deleted")
    func writeLog() async {
        let app = await TestApp()
        await app.mac.set { $0.saved = [.sample()] }
        #expect(await app.model.writeLog(of: entry(LogEvent(.write, "x", backup: "old"))) == "log of old")
        #expect(await app.model.writeLog(of: entry(LogEvent(.write, "x", backup: "gone")))?.contains("deleted") == true)
        #expect(await app.model.writeLog(of: entry(LogEvent(.write, "x"))) == nil)
    }
}
