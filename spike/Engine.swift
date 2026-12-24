// Throwaway code for task T0.8. Not part of the app, not written test-first.
import Foundation

struct Partition: Identifiable, Hashable, Sendable {
    let id: String      // disk4s1
    let drive: String
    let bus: String
    /// Decided by the bus, because Hackintoshes often report internal drives as external.
    var isUSB: Bool { bus == "USB" }
}

enum Engine {
    /// Runs a command and returns its exit code and combined output.
    static func run(_ path: String, _ arguments: [String], environment: [String: String] = [:]) async -> (code: Int32, output: Data) {
        await withCheckedContinuation { continuation in
            DispatchQueue.global().async {
                let process = Process()
                let pipe = Pipe()
                process.executableURL = URL(fileURLWithPath: path)
                process.arguments = arguments
                process.environment = ProcessInfo.processInfo.environment.merging(environment) { $1 }
                process.standardInput = FileHandle.nullDevice
                process.standardOutput = pipe
                process.standardError = pipe
                do { try process.run() } catch {
                    continuation.resume(returning: (-1, Data("\(error)".utf8)))
                    return
                }
                let output = pipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                continuation.resume(returning: (process.terminationStatus, output))
            }
        }
    }

    static func partitions() async -> [Partition] {
        let list = plist(await run("/usr/sbin/diskutil", ["list", "-plist"]).output)
        var result: [Partition] = []
        for disk in list["AllDisksAndPartitions"] as? [[String: Any]] ?? [] {
            for part in disk["Partitions"] as? [[String: Any]] ?? [] where part["Content"] as? String == "EFI" {
                guard let id = part["DeviceIdentifier"] as? String, let whole = disk["DeviceIdentifier"] as? String else { continue }
                let info = plist(await run("/usr/sbin/diskutil", ["info", "-plist", whole]).output)
                result.append(Partition(id: id, drive: info["MediaName"] as? String ?? whole, bus: info["BusProtocol"] as? String ?? "unknown"))
            }
        }
        return result
    }

    static func efiSafe(_ arguments: [String]) async -> (code: Int32, output: String) {
        let bin = Bundle.main.resourceURL!.appendingPathComponent("bin").path
        let result = await run("/bin/bash", [bin + "/efi-safe"] + arguments, environment: tools)
        return (result.code, String(decoding: result.output, as: UTF8.self))
    }

    static func addTestFile(to folder: URL) async -> (code: Int32, output: String) {
        let bin = Bundle.main.resourceURL!.appendingPathComponent("bin").path
        let file = folder.appendingPathComponent("EFI-SAFE-TEST.TXT")
        try? Data("Written by EFI Safe Spike.\n".utf8).write(to: file)
        let result = await run(bin + "/mcopy", ["-o", "-i", folder.appendingPathComponent("work.img").path, file.path, "::/EFI-SAFE-TEST.TXT"], environment: tools)
        return (result.code, String(decoding: result.output, as: UTF8.self))
    }

    private static var tools: [String: String] {
        ["PATH": Bundle.main.resourceURL!.appendingPathComponent("bin").path + ":/usr/bin:/bin:/usr/sbin:/sbin",
         "EFI_SAFE_DIALOG": "1", "EFI_SAFE_YES": "1"]
    }

    private static func plist(_ data: Data) -> [String: Any] {
        (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any] ?? [:]
    }
}
