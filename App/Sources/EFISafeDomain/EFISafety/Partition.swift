/// Identifies a partition by its GPT UUID. Device names such as `disk0s1` can change between restarts.
public struct PartitionID: Hashable, Sendable, CustomStringConvertible {
    public let description: String

    public init(_ uuid: String) {
        description = uuid.uppercased()
    }
}

public struct EFIPartition: Hashable, Sendable {
    public enum Connection: Hashable, Sendable {
        case `internal`, usb, other
    }

    public var id: PartitionID
    public var device: String
    public var driveName: String
    public var connection: Connection
    public var size: Int
    public var isMounted: Bool

    public init(id: PartitionID, device: String, driveName: String, connection: Connection, size: Int, isMounted: Bool) {
        self.id = id
        self.device = device
        self.driveName = driveName
        self.connection = connection
        self.size = size
        self.isMounted = isMounted
    }

    public func isSamePartition(as other: EFIPartition) -> Bool {
        id == other.id
    }
}

/// The EFI partitions connected right now, and which of them must not be used.
public struct PartitionList: Hashable, Sendable {
    public enum Lock: Hashable, Sendable {
        /// Several partitions carry the same UUID, usually because a drive was cloned.
        case sharedID(devices: [String])
    }

    public struct Entry: Hashable, Sendable {
        public let partition: EFIPartition
        public let lock: Lock?
    }

    public let entries: [Entry]

    public init(_ partitions: [EFIPartition]) {
        let devices = Dictionary(grouping: partitions, by: \.id).mapValues { $0.map(\.device).sorted() }
        entries = partitions.map { partition in
            let sharing = devices[partition.id] ?? []
            return Entry(partition: partition, lock: sharing.count > 1 ? .sharedID(devices: sharing) : nil)
        }
    }

    public func entry(forDevice device: String) -> Entry? {
        entries.first { $0.partition.device == device }
    }
}
