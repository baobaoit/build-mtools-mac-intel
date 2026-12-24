/// The SHA-256 of a file, as hexadecimal text.
public struct FileDigest: Hashable, Sendable, CustomStringConvertible {
    public let description: String

    public init(_ hex: String) {
        description = hex.lowercased()
    }
}
