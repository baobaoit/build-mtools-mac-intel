import BaoEFIDomain
import Foundation

/// The file that `efi-safe` keeps next to each copy, to find the partition again.
struct PartitionRecord {
    static let fileName = "partition.txt"

    let id: PartitionID
    let size: Int
    let digest: FileDigest
    let device: String

    init(id: PartitionID, size: Int, digest: FileDigest, device: String) {
        self.id = id
        self.size = size
        self.digest = digest
        self.device = device
    }

    init?(in folder: URL) {
        guard let text = try? String(contentsOf: folder.appending(path: Self.fileName), encoding: .utf8) else { return nil }
        let fields = text.split { $0 == " " || $0 == "\n" }.map(String.init)
        guard fields.count == 4, let size = Int(fields[1]) else { return nil }
        self.init(id: PartitionID(fields[0]), size: size, digest: FileDigest(fields[2]), device: fields[3])
    }

    func write(in folder: URL) throws {
        try Data("\(id) \(size) \(digest) \(device)\n".utf8).write(to: folder.appending(path: Self.fileName), options: .atomic)
    }
}

/// The SHA-256 of a file, nil if it cannot be read.
func digest(ofFile file: URL) async -> FileDigest? {
    guard let result = try? await Command("/usr/bin/shasum", ["-a", "256", file.path]).run(), result.exitCode == 0,
          let hex = result.output.split(separator: " ").first else { return nil }
    // shasum marks unusual file names with a backslash in front of the digest.
    return FileDigest(String(hex.drop { $0 == "\\" }))
}
