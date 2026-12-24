import BaoEFIDomain

public struct ConnectedDrives: Hashable, Sendable {
    public let partitions: PartitionList
    public let listedAt: Timestamp
}

/// The EFI partitions of the drives that are connected right now.
public struct ListPartitions: Sendable {
    private let source: any PartitionSource
    private let time: any TimeSource

    public init(source: any PartitionSource, time: any TimeSource) {
        self.source = source
        self.time = time
    }

    public func callAsFunction() async throws -> ConnectedDrives {
        ConnectedDrives(partitions: PartitionList(try await source.partitions()), listedAt: await time.now())
    }

    /// Yields each time it is worth looking again. Listen before the first list is made, so that no change is missed.
    public func changes() async -> AsyncStream<Void> {
        await source.changes()
    }
}
