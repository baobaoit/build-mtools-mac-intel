import BaoEFIDomain
import Foundation

/// Changes to an image on this Mac, without mounting it.
struct Mtools: Sendable {
    let tools: Toolbox
    let image: URL

    struct DiskFull: Error {}

    /// Copies every file out of the image into a new folder.
    func extractAll() async throws -> TemporaryFolder {
        let folder = try TemporaryFolder()
        // mcopy reports an empty image as an error, so that has to be told apart first.
        let list = try await tools.run("mdir", ["-b", "-i", image.path, "::/"])
        if !list.output.isEmpty { try await tools.run("mcopy", ["-s", "-n", "-i", image.path, "::/*", folder.url.path]) }
        return folder
    }

    /// Copies one file out of the image.
    func extract(_ path: String, to file: URL) async throws {
        try await tools.run("mcopy", ["-n", "-i", image.path, "::/" + Self.escaped(path), file.path])
    }

    /// Adds a folder to the top level of the image, together with its contents. Folders that exist are kept and filled.
    func add(_ folder: URL) async throws {
        do {
            try await tools.run("mcopy", ["-s", "-m", "-Q", "-i", image.path, folder.path, "::/"])
        } catch let failure as ToolFailure where failure.message.localizedCaseInsensitiveContains("disk full") {
            throw DiskFull()
        }
    }

    /// Deletes a file, or a folder with everything in it.
    func delete(_ path: String) async throws {
        try await tools.run("mdeltree", ["-i", image.path, "::/" + Self.escaped(path)])
    }

    func freeBytes() async throws -> Int {
        // The last line is, for example, "   41 275 392 bytes free".
        let result = try await tools.run("mdir", ["-i", image.path, "::/"])
        guard let line = result.output.split(separator: "\n").last(where: { $0.contains("bytes free") }),
              let bytes = Int(line.filter(\.isASCIIDigit)) else { throw ToolFailure(tool: "mdir", message: "no free space reported") }
        return bytes
    }

    /// Files always take whole clusters.
    func clusterSize() throws -> Int {
        let handle = try FileHandle(forReadingFrom: image)
        defer { try? handle.close() }
        let bytes = [UInt8](try handle.read(upToCount: 14) ?? Data())
        guard bytes.count == 14, case let size = (Int(bytes[11]) + Int(bytes[12]) << 8) * Int(bytes[13]), size > 0 else {
            throw ToolFailure(tool: "mtools", message: "this is not a FAT file system")
        }
        return size
    }

    /// mtools treats these as patterns.
    private static func escaped(_ path: String) -> String {
        path.map { "*?[]\\".contains($0) ? "\\\($0)" : String($0) }.joined()
    }
}

extension Character {
    fileprivate var isASCIIDigit: Bool { isASCII && isNumber }
}
