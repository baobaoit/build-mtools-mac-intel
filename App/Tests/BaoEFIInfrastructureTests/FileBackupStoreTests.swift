import BaoEFIApplication
import BaoEFIDomain
import BaoEFIInfrastructure
import Foundation
import Testing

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

    @Test("A pending write that cannot be read is an error, not forgotten")
    func brokenPending() async throws {
        try mac.put("broken", at: "Application Support/pending-write.json")
        await #expect(throws: (any Error).self) { try await mac.store.pendingWrite() }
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
