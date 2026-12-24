import BaoEFIApplication
import BaoEFIDomain
@testable import BaoEFITestSupport
import Synchronization
import Testing

/// Collects the stages a use case reports.
final class Stages: Sendable {
    private let list = Mutex<[Stage]>([])
    var all: [Stage] { list.withLock { $0 } }
    func add(_ stage: Stage) { list.withLock { $0.append(stage) } }
}

private func checkedSession() throws -> EditSession {
    var session = try EditSession(partition: .ssd, backup: .sample())
    let edit = try session.startEdit()
    session.finishEdit(edit, plan: .ready, report: CheckReport(Dictionary(uniqueKeysWithValues: Check.allCases.map { ($0, []) })), image: FileDigest("4567"))
    return session
}

@Suite("T2.6 Write EFI")
struct WriteEFITests {
    let mac = FakeMac()
    var write: WriteEFI { WriteEFI(partitions: mac, device: mac, backups: mac, images: mac) }

    @Test("Writes, forgets the pending write and ends the session")
    func success() async throws {
        let stages = Stages()
        let (session, outcome) = try await write(checkedSession()) { stages.add($0) }
        #expect(outcome == .written)
        #expect(session.state == .ended)
        #expect(stages.all == [.writing])
        #expect(await mac.calls == ["remember write", "write disk0s1", "forget write", "delete working copy"])
    }

    @Test("Never writes when the checks have not passed")
    func notChecked() async throws {
        await #expect(throws: WriteRefusal.notChecked) { try await write(EditSession(partition: .ssd, backup: .sample())) }
        #expect(await mac.calls.isEmpty)
    }

    @Test("Never writes when the backup or the checked image changed on this Mac")
    func filesChanged() async throws {
        await mac.set { $0.backupDigest = FileDigest("ff") }
        await #expect(throws: Backup.Unusable.fileChanged) { try await write(checkedSession()) }
        await mac.set { $0.backupDigest = FileDigest("0123"); $0.imageDigest = nil }
        await #expect(throws: WriteRefusal.notChecked) { try await write(checkedSession()) }
        #expect(await mac.calls.isEmpty)
    }

    @Test("A failed write keeps the edits", arguments: [WriteOutcome.rolledBack, .notWritten(.cancelled), .notWritten(.blocked)])
    func failure(outcome: WriteOutcome) async throws {
        await mac.set { $0.outcome = outcome }
        let (session, result) = try await write(checkedSession())
        #expect(result == outcome)
        #expect(session.state == .open)
        #expect(await mac.calls == ["remember write", "write disk0s1", "forget write"])
    }

    @Test("A damaged partition is remembered until it is repaired")
    func damaged() async throws {
        await mac.set { $0.outcome = .damaged }
        let (session, _) = try await write(checkedSession())
        #expect(session.state == .needsRestore)
        #expect(await mac.pending == PendingWrite(backup: .sample(), kind: .edit, damage: .damaged))
    }

    @Test("The outcome is reported even if it cannot be stored", arguments: [WriteOutcome.written, .damaged])
    func storingFails(outcome: WriteOutcome) async throws {
        await mac.set { $0.outcome = outcome; $0.storingResultFails = true }
        #expect(try await write(checkedSession()).1 == outcome)
        #expect(await mac.pending != nil, "so the log is read again when the app opens")
    }

    @Test("Never writes while an earlier write is unresolved")
    func unresolved() async throws {
        await mac.set { $0.pending = PendingWrite(backup: .sample(), kind: .edit) }
        await #expect(throws: UnresolvedWrite()) { try await write(checkedSession()) }
        #expect(await mac.calls.isEmpty)
    }
}

@Suite("T2.7 Resume a write when the app opens")
struct ResumeWriteTests {
    let mac = FakeMac()
    let pending = PendingWrite(backup: .sample(), kind: .edit)
    var resume: ResumeWrite { ResumeWrite(device: mac, backups: mac, time: mac) }

    @Test("Usually there is nothing to resume")
    func nothing() async throws {
        #expect(try await resume() == nil)
        #expect(await mac.calls.isEmpty)
    }

    @Test("Still writing: follows it to the end")
    func running() async throws {
        await mac.set { [pending] in $0.pending = pending; $0.statuses = [.running(.writing), .running(.verifying), .finished(.written)] }
        let stages = Stages()
        let resumed = try await resume { stages.add($0) }
        #expect(resumed == ResumedWrite(write: pending, outcome: .written))
        #expect(stages.all == [.writing, .verifying])
        #expect(await mac.calls == ["status", "wait", "status", "wait", "status", "forget write"])
    }

    @Test("Finished while the app was closed", arguments: [WriteOutcome.written, .rolledBack, .restored])
    func finished(outcome: WriteOutcome) async throws {
        await mac.set { [pending] in $0.pending = pending; $0.statuses = [.finished(outcome)] }
        #expect(try await resume()?.outcome == outcome)
        #expect(await mac.pending == nil)
    }

    @Test("Cut off by a power failure, or damaged: stays remembered until it is repaired", arguments: [
        (WriteStatus.cutOff, WriteOutcome.interrupted), (.finished(.damaged), .damaged),
    ])
    func unsafe(status: WriteStatus, outcome: WriteOutcome) async throws {
        await mac.set { [pending] in $0.pending = pending; $0.statuses = [status] }
        #expect(try await resume()?.outcome == outcome)
        #expect(await mac.pending == PendingWrite(backup: .sample(), kind: .edit, damage: outcome))
    }

    @Test("Damage is still reported when the app opens after a repair that did not happen", arguments: [
        WriteStatus.notStarted, .finished(.notWritten(.cancelled)),
    ])
    func repairDidNotHappen(status: WriteStatus) async throws {
        let repair = PendingWrite(backup: .sample(), kind: .restore, damage: .damaged)
        await mac.set { $0.pending = repair; $0.statuses = [status] }
        #expect(try await resume()?.outcome == .damaged)
        #expect(await mac.pending == repair)
    }

    @Test("A repair that finished while the app was closed settles the damage")
    func repaired() async throws {
        await mac.set { $0.pending = PendingWrite(backup: .sample(), kind: .restore, damage: .damaged); $0.statuses = [.finished(.restored)] }
        #expect(try await resume()?.outcome == .restored)
        #expect(await mac.pending == nil)
    }

    @Test("The app quit before anything was written")
    func notStarted() async throws {
        await mac.set { [pending] in $0.pending = pending; $0.statuses = [.notStarted] }
        #expect(try await resume()?.outcome == .notWritten(.other))
        #expect(await mac.pending == nil)
    }
}

@Suite("T2.8 Restore a backup")
struct RestoreBackupTests {
    let mac = FakeMac()
    var restore: RestoreBackup { RestoreBackup(partitions: mac, device: mac, backups: mac, time: mac) }

    init() async {
        await mac.set { $0.outcome = .restored; $0.saved = [.sample()] }
    }

    @Test("Backs up the current state first")
    func success() async throws {
        #expect(try await restore(.sample()) == .restored)
        #expect(await mac.calls == ["new draft", "copy disk0s1", "save draft", "remember write", "restore old to disk0s1", "forget write"])
        #expect(await mac.saved.count == 2)
    }

    @Test("Does not restore when the current state could not be backed up")
    func backupFails() async throws {
        await mac.set { $0.copyFailure = .cancelled }
        await #expect(throws: CopyFailure.cancelled) { try await restore(.sample()) }
        #expect(await !mac.calls.contains { $0.hasPrefix("restore") })
    }

    @Test("Refuses a changed backup and a partition that is not connected, before asking for a password")
    func refused() async throws {
        await mac.set { $0.backupDigest = FileDigest("ff") }
        await #expect(throws: Backup.Unusable.fileChanged) { try await restore(.sample()) }
        await mac.set { $0.backupDigest = FileDigest("0123"); $0.connected = [.usb] }
        await #expect(throws: WriteRefusal.notConnected) { try await restore(.sample()) }
        #expect(await mac.calls.isEmpty)
    }

    @Test("The outcome is reported even if it cannot be stored")
    func storingFails() async throws {
        await mac.set { $0.storingResultFails = true }
        #expect(try await restore(.sample()) == .restored)
    }

    @Test("Repairs a damaged partition at once, because its contents are not worth a backup")
    func repair() async throws {
        await mac.set { $0.pending = PendingWrite(backup: .sample(), kind: .edit, damage: .interrupted) }
        #expect(try await restore(.sample()) == .restored)
        #expect(await mac.calls == ["remember write", "restore old to disk0s1", "forget write"])
    }

    @Test("Nothing is restored while another drive is damaged or a write may still be running", arguments: [
        PendingWrite(backup: .sample(of: .usb), kind: .edit, damage: .damaged), PendingWrite(backup: .sample(), kind: .edit),
    ])
    func unresolved(pending: PendingWrite) async throws {
        await mac.set { $0.pending = pending }
        await #expect(throws: UnresolvedWrite()) { try await restore(.sample()) }
        #expect(await mac.calls.isEmpty)
    }

    @Test("A failed restore stays remembered")
    func fails() async throws {
        await mac.set { $0.outcome = .damaged }
        #expect(try await restore(.sample()) == .damaged)
        #expect(await mac.pending == PendingWrite(backup: .sample(), kind: .restore, damage: .damaged))
    }

    @Test("A cancelled repair does not forget that the partition is damaged", arguments: [WriteOutcome.notWritten(.cancelled), .notWritten(.busy)])
    func cancelledRepair(outcome: WriteOutcome) async throws {
        await mac.set { $0.pending = PendingWrite(backup: .sample(), kind: .edit, damage: .interrupted); $0.outcome = outcome }
        #expect(try await restore(.sample()) == outcome)
        #expect(await mac.pending?.damage == .interrupted)
    }
}

@Suite("T2.9 Manage backups")
struct ManageBackupsTests {
    let mac = FakeMac()
    var manage: ManageBackups { ManageBackups(backups: mac) }

    @Test("Shows the backups of one partition, newest first")
    func list() async throws {
        let new = Backup(id: "new", partition: EFIPartition.ssd.id, size: 200, digest: FileDigest("1"), createdAt: Timestamp(secondsSince1970: 1_798_000_000), isKnownGood: false)
        await mac.set { $0.saved = [.sample(), .sample(of: .usb, id: "usb"), new] }
        #expect(try await manage.backups(of: EFIPartition.ssd.id).map(\.id) == ["new", "old"])
    }

    @Test("Shows how much space all backups use")
    func size() async throws {
        await mac.set { $0.saved = [.sample(), .sample(of: .usb, id: "usb")] }
        #expect(try await manage.totalSize() == 400)
    }

    @Test("Marks and unmarks a known good backup")
    func knownGood() async throws {
        await mac.set { $0.saved = [.sample()] }
        let marked = try await manage.mark(.sample(), knownGood: true)
        #expect(marked.isKnownGood)
        #expect(await mac.saved == [marked])
        #expect(try await !manage.mark(marked, knownGood: false).isKnownGood)
    }

    @Test("Deletes a backup, but not a known good one")
    func delete() async throws {
        await mac.set { $0.saved = [.sample()] }
        await #expect(throws: ManageBackups.CannotDelete.knownGood) { try await manage.delete(.sample(isKnownGood: true)) }
        #expect(await mac.calls.isEmpty)
        try await manage.delete(.sample())
        #expect(await mac.saved.isEmpty)
    }

    @Test("Does not delete the backup that a damaged partition needs")
    func neededForRepair() async throws {
        await mac.set { $0.pending = PendingWrite(backup: .sample(), kind: .edit) }
        await #expect(throws: ManageBackups.CannotDelete.neededForRepair) { try await manage.delete(.sample()) }
        #expect(await mac.calls.isEmpty)
    }

    @Test("An export is compared with the original")
    func export() async throws {
        try await manage.export(.sample(), to: FolderPath("/Volumes/Safe"))
        #expect(await mac.calls == ["export old to /Volumes/Safe"])
        await mac.set { $0.exportDigest = FileDigest("ff") }
        await #expect(throws: ManageBackups.ExportFailed()) { try await manage.export(.sample(), to: FolderPath("/Volumes/Safe")) }
    }

    @Test("No other use case ever deletes a backup")
    func neverAutomatic() async throws {
        await mac.set { $0.saved = [.sample()] }
        let copied = try await CopyEFI(partitions: mac, device: mac, backups: mac, images: mac, time: mac)(EFIPartition.ssd.id)
        _ = copied
        _ = try await WriteEFI(partitions: mac, device: mac, backups: mac, images: mac)(checkedSession())
        await mac.set { $0.outcome = .restored }
        _ = try await RestoreBackup(partitions: mac, device: mac, backups: mac, time: mac)(.sample())
        #expect(await !mac.calls.contains { $0.hasPrefix("delete ") && $0 != "delete working copy" })
        #expect(await mac.saved.contains(.sample()))
    }
}

@Suite("T4.6 Giving up on a damaged drive")
struct ForgetDamageTests {
    let mac = FakeMac()
    var forget: ForgetDamage { ForgetDamage(partitions: mac, backups: mac) }

    @Test("A drive that is gone for good no longer blocks the others")
    func gone() async throws {
        await mac.set { $0.pending = PendingWrite(backup: .sample(of: .usb), kind: .edit, damage: .damaged); $0.connected = [.ssd] }
        try await forget()
        #expect(await mac.pending == nil)
    }

    @Test("Not while it is connected, because then it can be repaired")
    func connected() async throws {
        let write = PendingWrite(backup: .sample(of: .usb), kind: .edit, damage: .damaged)
        await mac.set { $0.pending = write }
        await #expect(throws: ForgetDamage.StillConnected.self) { try await forget() }
        #expect(await mac.pending == write)
    }

    @Test("Not while it may still be running")
    func running() async throws {
        let write = PendingWrite(backup: .sample(of: .usb), kind: .edit)
        await mac.set { $0.pending = write; $0.connected = [] }
        await #expect(throws: UnresolvedWrite.self) { try await forget() }
        #expect(await mac.pending == write)
    }
}

@Suite("T4.7 Looking at a backup before it is restored")
struct CheckBackupTests {
    let mac = FakeMac()
    var restore: RestoreBackup { RestoreBackup(partitions: mac, device: mac, backups: mac, time: mac) }

    @Test("Nothing is written while checking")
    func good() async throws {
        try await restore.check(.sample())
        #expect(await mac.calls.isEmpty)
    }

    @Test("A changed file or a missing drive is reported")
    func bad() async throws {
        await mac.set { $0.backupDigest = FileDigest("ffff") }
        await #expect(throws: Backup.Unusable.fileChanged) { try await restore.check(.sample()) }
        await mac.set { $0.connected = [.usb] }
        await #expect(throws: WriteRefusal.notConnected) { try await restore.check(.sample()) }
    }
}
