/// An exact copy of an EFI partition. It is never modified.
public struct Backup: Hashable, Sendable {
    public enum Unusable: Error, Hashable {
        case otherPartition, partitionResized, fileChanged
    }

    public let id: String
    public let partition: PartitionID
    public let size: Int
    public let digest: FileDigest
    public let createdAt: Timestamp
    public var isKnownGood: Bool

    public init(id: String, partition: PartitionID, size: Int, digest: FileDigest, createdAt: Timestamp, isKnownGood: Bool) {
        self.id = id
        self.partition = partition
        self.size = size
        self.digest = digest
        self.createdAt = createdAt
        self.isKnownGood = isKnownGood
    }

    public var canBeDeleted: Bool { !isKnownGood }

    /// - Parameter currentDigest: the digest of the backup file right now, nil if it cannot be read.
    public func checkRestore(to partition: EFIPartition, currentDigest: FileDigest?) throws(Unusable) {
        guard partition.id == self.partition else { throw .otherPartition }
        guard partition.size == size else { throw .partitionResized }
        guard currentDigest == digest else { throw .fileChanged }
    }
}
