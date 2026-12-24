/// How a write to a partition ended.
public enum WriteOutcome: Hashable, Sendable {
    public enum Reason: Hashable, Sendable, CaseIterable {
        /// macOS did not allow writing.
        case blocked
        /// The partition is no longer what it was when it was copied.
        case changed
        /// Another write is still running.
        case busy
        /// The person closed the password dialog.
        case cancelled
        case other
    }

    /// Written, read back and compared.
    case written
    case restored
    /// The partition was not touched.
    case notWritten(Reason)
    /// The write failed and the original contents were put back.
    case rolledBack
    /// The write failed and so did putting the original contents back.
    case damaged
    /// The writer was cut off, for example by a power failure.
    case interrupted

    public var mayBeDamaged: Bool { self == .damaged || self == .interrupted }
}
