/// The SHA-256 of a file, as hexadecimal text.
public struct FileDigest: Hashable, Sendable, CustomStringConvertible {
    public let description: String

    public init(_ hex: String) {
        description = hex.lowercased()
    }
}

extension FileDigest {
    public static let emptyFile = FileDigest("e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
}
