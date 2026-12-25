import BaoEFIApplication
import BaoEFIDomain
@testable import BaoEFIInfrastructure
import Foundation
import Synchronization
import Testing

/// Writes down what is flushed, and can fail.
private final class Flushes: Sendable {
    struct Failed: Error {}
    private let list = Mutex<[String]>([])
    let failsAt: String?
    init(failsAt: String? = nil) { self.failsAt = failsAt }

    var all: [String] { list.withLock { $0 } }
    /// - Parameter file: written down with the last two folders.
    @Sendable func add(_ file: URL) throws {
        list.withLock { $0.append(file.pathComponents.suffix(3).joined(separator: "/")) }
        guard FileManager.default.fileExists(atPath: file.path), file.lastPathComponent != failsAt else { throw Failed() }
    }
}

@Suite("T3.9 Storing backups", .enabled(if: StandIns.isSupported))
struct FileBackupStoreTests {
    let mac: StandIns
    init() throws { mac = try StandIns() }

    @Test("A backup is found again when the app opens, without its working copy")
    func roundTrip() async throws {
        var backup = try await mac.backup()
        #expect(try await mac.store.backups() == [backup])
        #expect(await mac.store.digest(of: backup) == backup.digest)
        #expect(!FileManager.default.fileExists(atPath: mac.folders.image(.workingCopy(backup)).path))
        backup.isKnownGood = true
        try await mac.store.save(backup)
        #expect(try await mac.store.backups() == [backup])
    }

    @Test("A draft is not a backup, and leaves nothing behind when discarded or forgotten")
    func drafts() async throws {
        let draft = try await mac.store.newDraft()
        _ = try await mac.device.copy(mac.partition, to: draft) { _ in }
        #expect(try await mac.store.backups().isEmpty)
        await mac.store.discard(draft)
        let forgotten = try await mac.store.newDraft()
        _ = try await mac.device.copy(mac.partition, to: forgotten) { _ in }
        await mac.store.removeForgottenDrafts()
        #expect(try mac.sh("find 'Application Support' -name '*.img'") == "")
    }

    @Test("A copy becomes a backup only after all of it has reached the disk")
    func flushed() async throws {
        let flushes = Flushes(), store = FileBackupStore(folders: mac.folders, flush: flushes.add)
        let backup = try await mac.backup(in: store), names = ["original.img", "partition.txt", "info.json.new"]
        #expect(flushes.all.prefix(3).map { $0 } == names.map { "Drafts/\(backup.id)/\($0)" })
        #expect(flushes.all.last?.hasSuffix("Application Support/Backups") == true, "and after it was moved")
    }

    @Test("When the disk does not take it, there is no backup", arguments: ["original.img", "info.json.new"])
    func notFlushed(name: String) async throws {
        let store = FileBackupStore(folders: mac.folders, flush: Flushes(failsAt: name).add)
        await #expect(throws: Flushes.Failed.self) { try await mac.backup(in: store) }
        #expect(try await mac.store.backups().isEmpty)
    }

    @Test("Two copies made in the same second do not collide")
    func names() async throws {
        let first = try await mac.backup(), second = try await mac.backup()
        #expect(first.id != second.id)
        #expect(try await mac.store.backups().count == 2)
    }

    @Test("When its information is lost or broken, a backup is still listed and can be restored", arguments: ["rm", "echo broken >"])
    func lostInformation(damage: String) async throws {
        let backup = try await mac.backup()
        try mac.sh("\(damage) '\(mac.folders.backup(backup.id).path)/info.json'")
        let found = try #require(try await mac.store.backups().first)
        #expect(found.id == backup.id)
        #expect(found.partition == backup.partition)
        #expect(found.digest == backup.digest)
        #expect(found.size == backup.size)
        try mac.sh("printf x | dd of=\"$DEVICE\" bs=1 seek=5000000 conv=notrunc 2>/dev/null")
        #expect(await mac.device.restore(found, to: mac.partition) { _ in } == .restored)
        #expect(try mac.deviceDigest() == backup.digest)
    }

    @Test("When only the file of efi-safe is lost, the backup can still be restored")
    func lostPartitionFile() async throws {
        let backup = try await mac.backup()
        try mac.sh("rm '\(mac.folders.backup(backup.id).path)/partition.txt'")
        #expect(try await mac.store.backups() == [backup])
        #expect(await mac.device.restore(backup, to: mac.partition) { _ in } == .restored)
    }

    @Test("Other files in the folder are ignored")
    func strangers() async throws {
        let backup = try await mac.backup()
        try mac.put("x", at: "Application Support/Backups/.DS_Store")
        try mac.put("x", at: "Application Support/Backups/Notes/a.txt")
        #expect(try await mac.store.backups() == [backup])
    }

    @Test("A changed or missing backup file is noticed")
    func digest() async throws {
        let backup = try await mac.backup(), image = mac.folders.image(.original(backup)).path
        try mac.sh("chmod u+w '\(image)'; printf x | dd of='\(image)' bs=1 seek=100 conv=notrunc 2>/dev/null")
        #expect(await mac.store.digest(of: backup) != backup.digest)
        try mac.sh("rm -f '\(image)'")
        #expect(await mac.store.digest(of: backup) == nil)
    }

    @Test("An export is complete enough for efi-safe to restore it, and never overwrites another one")
    func export() async throws {
        let backup = try await mac.backup(), target = mac.folder.appending(path: "My drive")
        try mac.sh("mkdir 'My drive'")
        #expect(try await mac.store.export(backup, to: FolderPath(target.path)) == backup.digest)
        #expect(try await mac.store.export(backup, to: FolderPath(target.path)) == backup.digest)
        let exports = try mac.sh("ls 'My drive'").split(separator: "\n")
        #expect(exports.count == 2)
        try mac.sh("EFI_SAFE_YES=1 PATH=\"$PWD/bin:$PATH\" ./efi-safe restore 'My drive/\(exports[0])' >/dev/null 2>&1")
    }

    @Test("An export reaches the drive before it is compared, and is read back from there")
    func exportFlushed() async throws {
        let backup = try await mac.backup(), target = FolderPath(mac.folder.appending(path: "My drive").path)
        try mac.sh("mkdir 'My drive'")
        let flushes = Flushes()
        _ = try await FileBackupStore(folders: mac.folders, flush: flushes.add).export(backup, to: target)
        #expect(flushes.all.map { $0.split(separator: "/").last.map(String.init) } == ["original.img", "info.json", "partition.txt", "BaoEFI \(backup.id)"])
        await #expect(throws: Flushes.Failed.self) {
            try await FileBackupStore(folders: mac.folders, flush: Flushes(failsAt: "original.img").add).export(backup, to: target)
        }
        #expect(try mac.sh("ls 'My drive'").split(separator: "\n").count == 1, "a failed export leaves nothing behind")
    }

    @Test("Deleting removes the whole backup")
    func delete() async throws {
        try await mac.store.delete(mac.backup())
        #expect(try await mac.store.backups().isEmpty)
        #expect(try mac.sh("find 'Application Support/Backups' -mindepth 1") == "")
    }

    @Test("A pending write is remembered across launches, with its damage", arguments: [nil, WriteOutcome.damaged, .interrupted])
    func pending(damage: WriteOutcome?) async throws {
        #expect(try await mac.store.pendingWrite() == nil)
        let write = PendingWrite(backup: try await mac.backup(), kind: .restore, damage: damage)
        try await mac.store.setPendingWrite(write)
        #expect(try await mac.store.pendingWrite() == write)
        try await mac.store.setPendingWrite(nil)
        #expect(try await mac.store.pendingWrite() == nil)
    }

    @Test("It also remembers that Target was set (AT-34), and a record of an earlier version of the app can still be read")
    func pendingTarget() async throws {
        let write = PendingWrite(backup: try await mac.backup(), kind: .restoreOpenCore, setsTarget: true)
        try await mac.store.setPendingWrite(write)
        #expect(try await mac.store.pendingWrite() == write)
        // Earlier versions wrote only these.
        let file = mac.folder.appending(path: "Application Support/pending-write.json")
        var record = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        #expect(record.removeValue(forKey: "setsTarget") as? Bool == true)
        #expect(Set(record.keys) == ["backup", "kind"])
        try JSONSerialization.data(withJSONObject: record).write(to: file)
        #expect(try await mac.store.pendingWrite() == PendingWrite(backup: write.backup, kind: .restoreOpenCore))
    }

    @Test("A pending write that cannot be read is an error, not forgotten")
    func brokenPending() async throws {
        try mac.put("broken", at: "Application Support/pending-write.json")
        await #expect(throws: UnreadableRecord()) { try await mac.store.pendingWrite() }
        try await mac.store.setPendingWrite(nil)
        #expect(try await mac.store.pendingWrite() == nil)
    }

    @Test("Finds the write with the newest log. The log of a copy is not one of a write.")
    func newestWrite() async throws {
        let first = try await mac.backup(), second = try await mac.backup(), third = try await mac.backup()
        #expect(await mac.store.newestWrite() == nil)
        for (backup, day) in [(first, "2026-12-03"), (second, "2026-12-04"), (third, "2026-12-05")] {
            let log = mac.folders.log(of: backup).path
            if backup != third { try mac.sh("echo '--- today push disk9s1' > '\(log)'") }
            try mac.sh("touch -d \(day) '\(log)'")
        }
        #expect(await mac.store.newestWrite() == PendingWrite(backup: second, kind: .edit))
    }

    @Test("When the newest write has caused damage, an older one does not stand in for it")
    func newestWriteDamaged() async throws {
        let good = try await mac.backup(), bad = try await mac.backup()
        try mac.sh("printf '%s\\n' '--- today push disk9s1' '@ result written' finished > '\(mac.folders.log(of: good).path)'")
        try mac.sh("touch -d 2026-12-03 '\(mac.folders.log(of: good).path)'")
        try mac.sh("printf '%s\\n' '--- today push disk9s1' '@ result damaged' finished > '\(mac.folders.log(of: bad).path)'")
        try await mac.store.setPendingWrite(PendingWrite(backup: bad, kind: .edit, damage: .damaged))
        try mac.put("broken", at: "Application Support/pending-write.json")
        #expect(await mac.store.newestWrite() == nil)
        let resume = ResumeWrite(device: mac.device, backups: mac.store, time: SystemTime())
        await #expect(throws: UnreadableRecord()) { try await resume.pending() }
        #expect(try mac.sh("cat 'Application Support/pending-write.json'") == "broken", "nothing is forgotten")

        // A repair writes a new log, which then settles it.
        try mac.sh("printf '%s\\n' '--- today restore disk9s1' '@ result restored' finished > '\(mac.folders.log(of: good).path)'")
        #expect(try await resume.pending() == nil)
        #expect(try await mac.store.pendingWrite() == nil)
    }

    @Test("Knows the free space, even before the first backup")
    func freeSpace() async throws {
        #expect(try #require(await mac.store.freeSpace()) > 1_000_000)
    }

    @Test("Remembers the folder across launches")
    func preferences() async throws {
        let name = "BaoEFI.tests.\(UUID().uuidString)"
        defer { UserDefaults.standard.removePersistentDomain(forName: name) }
        #expect(await StoredPreferences(suite: name).folder() == nil)
        await StoredPreferences(suite: name).remember(FolderPath("/a b/OC"))
        #expect(await StoredPreferences(suite: name).folder() == FolderPath("/a b/OC"))
    }

    @Test("Other accounts on this Mac cannot read the backups")
    func permissions() async throws {
        _ = try await mac.backup()
        #expect(try mac.sh("stat -c %a 'Application Support' 2>/dev/null || stat -f %Lp 'Application Support'") == "700\n")
    }
}

@Suite("T4.12 Getting files to the disk and back")
struct DiskTests {
    /// How much of a file macOS or Linux still holds in memory, from 0 to 1.
    private func cachedPart(of file: URL) throws -> Double {
        let handle = try FileHandle(forReadingFrom: file), size = Int(try handle.seekToEnd()), page = Int(getpagesize())
        let map = try #require(mmap(nil, size, PROT_READ, MAP_SHARED, handle.fileDescriptor, 0))
        defer { munmap(map, size) }
        #if canImport(Darwin)
        var pages = [CChar](repeating: 0, count: (size + page - 1) / page)
        #else
        var pages = [UInt8](repeating: 0, count: (size + page - 1) / page)
        #endif
        try #require(mincore(map, size, &pages) == 0)
        return Double(pages.count { $0 & 1 != 0 }) / Double(pages.count)
    }

    @Test("After flushing, a file can be read from the drive instead of from memory")
    func readBack() throws {
        let folder = try TemporaryFolder(), file = folder.url.appending(path: "a")
        try Data(repeating: 7, count: 20_000_000).write(to: file)
        #expect(try cachedPart(of: file) > 0.9)
        try Disk.flush(file)
        Disk.forgetCached(file)
        #expect(try cachedPart(of: file) < 0.1)
        #expect(try Data(contentsOf: file) == Data(repeating: 7, count: 20_000_000))
    }

    @Test("A file that is not there cannot be flushed; folders can")
    func flush() throws {
        let folder = try TemporaryFolder()
        try Disk.flush(folder.url)
        #expect(throws: (any Error).self) { try Disk.flush(folder.url.appending(path: "a")) }
    }
}
