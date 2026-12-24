import BaoEFIApplication
import BaoEFIDomain
import BaoEFIInfrastructure
import Foundation
import Synchronization
import Testing

final class Stages: Sendable {
    private let list = Mutex<[Stage]>([])
    var all: [Stage] { list.withLock { $0 } }
    func add(_ stage: Stage) { list.withLock { $0.append(stage) } }
}

@Suite("T3.2 Reading the log of efi-safe")
struct WriteLogTests {
    @Test("Every way a write can end", arguments: [
        ("written", WriteOutcome.written), ("restored", .restored), ("rolled-back", .rolledBack), ("damaged", .damaged),
        ("not-written blocked", .notWritten(.blocked)), ("not-written changed", .notWritten(.changed)),
        ("not-written busy", .notWritten(.busy)), ("not-written stopped", .notWritten(.appClosed)), ("not-written other", .notWritten(.other)),
    ])
    func results(text: String, outcome: WriteOutcome) {
        #expect(WriteLog("--- today push disk0s1\n@ checking\n@ writing\n@ result \(text)\nfinished\n").outcome == outcome)
    }

    @Test("A result it does not know is treated as possible damage", arguments: ["@ result something\nfinished\n", "@ writing\nfinished\n"])
    func unknown(text: String) {
        #expect(WriteLog(text).outcome == .interrupted)
    }

    @Test("Without the last line there is no outcome yet", arguments: ["", "--- today push disk0s1\n", "@ writing\n", "@ result written\n"])
    func unfinished(text: String) {
        #expect(WriteLog(text).outcome == nil)
    }

    @Test("Stages are read, everything else is a message")
    func stages() {
        let log = WriteLog("--- today push disk0s1\n@ checking\n200+0 records in\n@ writing\n@ verif")
        #expect(log.stage == .writing)
    }

    @Test("Without a sign of writing, nothing was written", arguments: ["", "@ checking\n", "@ checking\n@ result not-written changed\n"])
    func nothingWritten(text: String) {
        #expect(!WriteLog("--- today push disk0s1\n" + text).mayHaveWritten)
    }

    @Test("Everything else counts as writing, also words it does not know", arguments: [
        "@ checking\n@ writing\n", "@ writing\n@ verifying\n@ result not-written blocked\n", "@ checking\n@ something\n", "@ result written\n",
    ])
    func written(text: String) {
        #expect(WriteLog("--- today push disk0s1\n" + text).mayHaveWritten)
    }

    @Test("Only the last write in the log counts")
    func lastWrite() {
        let log = WriteLog("--- a\n@ writing\n@ result written\nfinished\n--- b\n@ checking\n")
        #expect(log.outcome == nil)
        #expect(log.stage == .checking)
    }
}

@Suite("T3.2 Using efi-safe", .enabled(if: StandIns.isSupported))
struct EFISafeDeviceTests {
    let mac: StandIns
    init() throws { mac = try StandIns() }

    @Test("Copies the partition into a draft")
    func copy() async throws {
        let stages = Stages(), draft = try await mac.store.newDraft()
        let digest = try await mac.device.copy(mac.partition, to: draft) { stages.add($0) }
        #expect(try digest == mac.deviceDigest())
        #expect(stages.all.first == .checking)
        #expect(stages.all.last == .verifying)
    }

    @Test("Tells why a copy failed")
    func copyFails() async throws {
        let draft = try await mac.store.newDraft()
        try mac.sh("touch cancel")
        #expect(await copyResult(mac.partition, draft) == .failure(.cancelled))
        try mac.sh("rm cancel")
        try mac.fake("df", "printf 'header\\ndisk 1000 900 100 90%% /\\n'")
        #expect(await copyResult(mac.partition, draft) == .failure(.notEnoughDiskSpace))
        var gone = mac.partition
        gone.device = "disk0s1"
        try mac.sh("rm bin/df")
        try mac.fake("diskutil", "exit 1")
        #expect(await copyResult(gone, draft) == .failure(.other("partition not found: disk0s1")))
    }

    private func copyResult(_ partition: EFIPartition, _ draft: BackupDraft) async -> Result<FileDigest, CopyFailure> {
        do { return .success(try await mac.device.copy(partition, to: draft) { _ in }) } catch { return .failure(error) }
    }

    @Test("Refuses when the partition is no longer the one that was chosen")
    func otherPartition() async throws {
        let draft = try await mac.store.newDraft()
        var other = mac.partition
        other.id = PartitionID("U-2")
        let result = await copyResult(other, draft)
        #expect(throws: CopyFailure.self) { try result.get() }
    }

    @Test("Writes the edited image and reports each stage")
    func write() async throws {
        let backup = try await mac.backup(), request = try await mac.edited(backup), stages = Stages()
        #expect(await mac.device.write(request) { stages.add($0) } == .written)
        #expect(try mac.deviceDigest() == request.image)
        #expect(stages.all.first == .checking)
    }

    @Test("Closing the password dialog writes nothing")
    func cancel() async throws {
        let backup = try await mac.backup(), request = try await mac.edited(backup)
        try mac.sh("touch cancel")
        #expect(await mac.device.write(request) { _ in } == .notWritten(.cancelled))
        #expect(await mac.device.restore(backup, to: mac.partition) { _ in } == .notWritten(.cancelled))
        #expect(try mac.deviceDigest() == backup.digest)
    }

    @Test("An image that changed after the checks is not written")
    func changedImage() async throws {
        let backup = try await mac.backup(), request = try await mac.edited(backup)
        try mac.sh("mdel -i '\(mac.folders.image(.workingCopy(backup)).path)' ::/EFI/new.txt")
        guard case .notWritten(.refused(let reason)) = await mac.device.write(request, onStage: { _ in }) else { Issue.record("must be refused"); return }
        #expect(reason.hasSuffix("work.img is not the image that was checked"))
        #expect(try mac.deviceDigest() == backup.digest)
    }

    @Test("When efi-safe finds something, its own words are the reason")
    func refused() async throws {
        let backup = try await mac.backup(), request = try await mac.edited(backup, adding: "/EFI/OC/Kexts/A.kext")
        #expect(await mac.device.write(request) { _ in } == .notWritten(.refused("Empty kext: /EFI/OC/Kexts/A.kext")))
        #expect(try mac.deviceDigest() == backup.digest)
    }

    @Test("Files outside EFI/OC are not its business")
    func outside() async throws {
        let backup = try await mac.backup(), request = try await mac.edited(backup, adding: "/EFI/Other/A.kext")
        #expect(await mac.device.write(request) { _ in } == .written)
    }

    @Test("Cut off while it was still checking: nothing was written")
    func cutOffWhileChecking() async throws {
        let backup = try await mac.backup(), request = try await mac.edited(backup)
        try mac.fake("osascript", "echo '@ checking' >> '\(mac.folders.log(of: backup).path)'; exit 1")
        #expect(await mac.device.write(request) { _ in } == .notWritten(.other))
        try mac.fake("osascript", "printf '@ checking\\n@ writing\\n' >> '\(mac.folders.log(of: backup).path)'; exit 1")
        #expect(await mac.device.write(request) { _ in } == .interrupted)
    }

    @Test("efi-safe knows this app, to write nothing after it was closed")
    func appIsKnown() async throws {
        let backup = try await mac.backup(), request = try await mac.edited(backup)
        try mac.fake("ps", "echo \"$*\" >> '\(mac.folder.path)/ps-calls'; exec /usr/bin/ps \"$@\"")
        #expect(await mac.device.write(request) { _ in } == .written)
        let calls = try mac.sh("cat ps-calls").split(separator: "\n")
        #expect(calls.count == 2, "before the password dialog and right before writing")
        #expect(calls.allSatisfy { $0.hasSuffix("-p \(ProcessInfo.processInfo.processIdentifier)") })
    }

    @Test("Reports a rollback, a failed rollback and a blocked write", arguments: [("1", WriteOutcome.rolledBack), ("2", .damaged), ("blocked", .notWritten(.blocked))])
    func faults(faults: String, outcome: WriteOutcome) async throws {
        let backup = try await mac.backup(), request = try await mac.edited(backup)
        try mac.sh("echo \(faults) > faults")
        #expect(await mac.device.write(request) { _ in } == outcome)
        if outcome != .damaged { #expect(try mac.deviceDigest() == backup.digest) }
        try mac.sh("rm -f faults")
        #expect(await mac.device.restore(backup, to: mac.partition) { _ in } == .restored)
        #expect(try mac.deviceDigest() == backup.digest)
    }

    @Test("The messages of a write can be shown")
    func messages() async throws {
        let backup = try await mac.backup(), request = try await mac.edited(backup)
        _ = await mac.device.write(request) { _ in }
        #expect(await mac.device.log(of: backup).contains("was written and verified"))
    }
}

@Suite("T3.2 State of a write after the app was closed", .enabled(if: StandIns.isSupported))
struct WriteStatusTests {
    let mac: StandIns, backup: Backup, write: PendingWrite
    init() async throws {
        mac = try StandIns()
        backup = try await mac.backup()
        write = PendingWrite(backup: backup, kind: .edit)
        try await mac.store.setPendingWrite(write)
    }

    private func log(_ text: String) throws { try Data(text.utf8).write(to: mac.folders.log(of: backup)) }
    /// A lock held by a process of root (pid 1, always alive) or by one that has ended.
    private func lock(alive: Bool) throws {
        try mac.sh("mkdir run/efi-safe-U-1.lock; \(alive ? "echo 1" : "true & wait $!; echo $!") > run/efi-safe-U-1.lock/pid")
    }

    @Test("Nothing in the log: it never started")
    func notStarted() async throws {
        #expect(await mac.device.status(of: write) == .notStarted)
        try log("--- today push disk9s1\n")
        #expect(await mac.device.status(of: write) == .notStarted)
        try log("--- today push disk9s1\n@ checking\n")
        #expect(await mac.device.status(of: write) == .notStarted, "cut off before anything was written")
    }

    @Test("Held by a living process: still running")
    func running() async throws {
        try log("--- today push disk9s1\n@ checking\n@ writing\n")
        try lock(alive: true)
        #expect(await mac.device.status(of: write) == .running(.writing))
    }

    @Test("Running, but no stage reported yet")
    func starting() async throws {
        try log("--- today push disk9s1\n")
        try lock(alive: true)
        #expect(await mac.device.status(of: write) == .running(.checking))
    }

    @Test("No lock, or a dead process, and no end: cut off", arguments: [true, false])
    func cutOff(staleLock: Bool) async throws {
        try log("--- today push disk9s1\n@ checking\n@ writing\n")
        if staleLock { try lock(alive: false) }
        #expect(await mac.device.status(of: write) == .cutOff)
    }

    @Test("Finished: the outcome counts, even while the lock is being removed")
    func finished() async throws {
        try log("--- today push disk9s1\n@ writing\n@ result rolled-back\nfinished\n")
        try lock(alive: true)
        #expect(await mac.device.status(of: write) == .finished(.rolledBack))
    }

    @Test("The result of an earlier write is never taken for the new one")
    func earlierWrite() async throws {
        try log("--- today push disk9s1\n@ writing\n@ result written\nfinished\n")
        try await mac.store.setPendingWrite(PendingWrite(backup: backup, kind: .restore))
        #expect(await mac.device.status(of: write) == .notStarted)
        #expect(await mac.device.log(of: backup).contains("--- today push"), "but its messages are kept")
    }
}
