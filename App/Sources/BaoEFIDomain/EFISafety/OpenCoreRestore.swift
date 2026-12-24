/// Puts only `EFI/OC` back to the state of a backup. Everything else on the partition stays.
public struct OpenCoreRestore: Hashable, Sendable {
    public enum Refusal: Error, Hashable {
        /// Restoring it would only delete the OpenCore that is there now.
        case notInBackup
        case alreadyTheSame
        /// The files in the edited copy are not those of the backup.
        case notTheSameFiles
        case otherPartition
    }

    private let wanted: FileTree
    /// A copy of the whole partition as it is now. A write that fails goes back to it.
    private let current: Backup

    /// - Parameters:
    ///   - wanted: `EFI/OC` in the backup to restore.
    ///   - existing: `EFI/OC` in `current`.
    public init(of wanted: FileTree, over existing: FileTree, current: Backup) throws(Refusal) {
        guard !wanted.paths.isEmpty else { throw .notInBackup }
        guard wanted != existing else { throw .alreadyTheSame }
        self.wanted = wanted
        self.current = current
    }

    /// - Parameters:
    ///   - image: the digest of the copy of `current` with the old `EFI/OC` in it.
    ///   - contents: `EFI/OC` in that copy.
    public func writeRequest(to partition: EFIPartition, image: FileDigest, contents: FileTree) throws(Refusal) -> WriteRequest {
        guard partition.id == current.partition else { throw .otherPartition }
        guard contents == wanted else { throw .notTheSameFiles }
        return WriteRequest(partition: partition, backup: current, image: image, isRestore: true)
    }
}
