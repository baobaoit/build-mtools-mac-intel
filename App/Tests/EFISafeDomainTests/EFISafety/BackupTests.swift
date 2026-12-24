import EFISafeDomain
import Testing

@Suite("T1.10 Backup")
struct BackupTests {
    let backup = Backup.sample()

    @Test("Can be restored to its own partition, whatever its device name is now")
    func ownPartition() throws {
        var ssd = EFIPartition.ssd
        ssd.device = "disk2s1"
        try backup.checkRestore(to: ssd, currentDigest: FileDigest("0123"))
    }

    @Test("Cannot be restored to another partition")
    func otherPartition() {
        #expect(throws: Backup.Unusable.otherPartition) { try backup.checkRestore(to: .usb, currentDigest: FileDigest("0123")) }
    }

    @Test("Cannot be restored when the partition was resized")
    func resized() {
        var ssd = EFIPartition.ssd
        ssd.size = 300
        #expect(throws: Backup.Unusable.partitionResized) { try backup.checkRestore(to: ssd, currentDigest: FileDigest("0123")) }
    }

    @Test("Cannot be used when its file changed or cannot be read", arguments: [FileDigest("ffff"), nil])
    func modified(digest: FileDigest?) {
        #expect(throws: Backup.Unusable.fileChanged) { try backup.checkRestore(to: .ssd, currentDigest: digest) }
    }

    @Test("A known good backup must be unmarked before it can be deleted")
    func deleting() {
        var backup = Backup.sample(isKnownGood: true)
        #expect(!backup.canBeDeleted)
        backup.isKnownGood = false
        #expect(backup.canBeDeleted)
    }
}
