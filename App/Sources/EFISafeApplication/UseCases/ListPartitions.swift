import EFISafeDomain

public struct ListPartitions: Sendable {
    private let source: any PartitionSource

    public init(source: any PartitionSource) {
        self.source = source
    }

    /// The connected EFI partitions, now and after every change.
    public func updates() async -> AsyncThrowingStream<PartitionList, any Error> {
        // Listen first, so that no change is missed while the first list is made.
        let changes = await source.changes()
        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    continuation.yield(PartitionList(try await source.partitions()))
                    for await _ in changes {
                        continuation.yield(PartitionList(try await source.partitions()))
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
