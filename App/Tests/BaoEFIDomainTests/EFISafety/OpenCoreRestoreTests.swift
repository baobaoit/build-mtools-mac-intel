import BaoEFIDomain
import Testing

@Suite("T4.10 Putting only EFI/OC back")
struct OpenCoreRestoreTests {
    private let partition = EFIPartition(id: PartitionID("A"), device: "disk0s1", driveName: "SSD", connection: .internal, size: 200, isMounted: false)
    private let current = Backup(id: "now", partition: PartitionID("A"), size: 200, digest: FileDigest("1"), createdAt: Timestamp(secondsSince1970: 1), isKnownGood: false)

    private func tree(_ files: [String: String], folders: [String] = []) throws -> FileTree {
        try FileTree(files: files.map { (EFIPath($0.key), FileDigest($0.value)) }, folders: folders.map { EFIPath($0) })
    }

    @Test("May be written when the edited copy holds exactly the files of the backup")
    func allowed() throws {
        let wanted = try tree(["config.plist": "1"])
        let restore = try OpenCoreRestore(of: wanted, over: try tree(["config.plist": "2"]), current: current)
        let request = try restore.writeRequest(to: partition, image: FileDigest("9"), contents: wanted)
        #expect(request.backup == current, "the state before the restore is what a failed write goes back to")
        #expect(request.image == FileDigest("9"))
        #expect(request.isRestore)
    }

    @Test("Never written when a file is missing, different or too many", arguments: [
        ["config.plist": "1"], ["config.plist": "1", "a.aml": "3"], ["config.plist": "1", "a.aml": "2", "b.aml": "4"],
    ])
    func different(result: [String: String]) throws {
        let restore = try OpenCoreRestore(of: tree(["config.plist": "1", "a.aml": "2"]), over: tree([:]), current: current)
        #expect(throws: OpenCoreRestore.Refusal.self) { try restore.writeRequest(to: partition, image: FileDigest("9"), contents: tree(result)) }
    }

    @Test("Never written to another partition")
    func otherPartition() throws {
        var other = partition
        other.id = PartitionID("B")
        let wanted = try tree(["config.plist": "1"])
        let restore = try OpenCoreRestore(of: wanted, over: tree([:]), current: current)
        #expect(throws: OpenCoreRestore.Refusal.otherPartition) { try restore.writeRequest(to: other, image: FileDigest("9"), contents: wanted) }
    }

    @Test("A backup without files in EFI/OC would only delete OpenCore")
    func empty() throws {
        #expect(throws: OpenCoreRestore.Refusal.notInBackup) { try OpenCoreRestore(of: tree([:], folders: ["Kexts"]), over: tree(["config.plist": "1"]), current: current) }
    }

    @Test("Nothing is written if EFI/OC is already the same")
    func same() throws {
        let files = try tree(["config.plist": "1", "Kexts/A.kext/x": "2"])
        #expect(throws: OpenCoreRestore.Refusal.alreadyTheSame) { try OpenCoreRestore(of: files, over: files, current: current) }
    }
}
