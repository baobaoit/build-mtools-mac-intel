import BaoEFIApplication
import BaoEFIDomain
import Foundation

public struct DiskutilPartitions: PartitionSource {
    private let tools: Toolbox

    public init(tools: Toolbox) {
        self.tools = tools
    }

    public func partitions() async throws -> [EFIPartition] {
        guard let disks = try await answer(["list", "-plist"])["AllDisksAndPartitions"] as? [[String: Any]] else {
            throw ToolFailure(tool: "diskutil", message: "the list of drives cannot be read")
        }
        let devices = disks.flatMap { disk -> [(disk: String, partition: String)] in
            guard let id = disk["DeviceIdentifier"] as? String else { return [] }
            let partitions = (disk["Partitions"] as? [[String: Any]] ?? []).filter { $0["Content"] as? String == "EFI" }
            return partitions.compactMap { $0["DeviceIdentifier"] as? String }.map { (id, $0) }
        }

        var result: [EFIPartition] = []
        for (disk, device) in devices {
            // A drive may have been removed since the list was made.
            guard let info = try? await answer(["info", "-plist", device]), let drive = try? await answer(["info", "-plist", disk]),
                  let partition = Self.partition(device, info: info, drive: drive) else { continue }
            result.append(partition)
        }
        return result
    }

    /// Nil without a UUID: such a partition cannot be recognized again after it was copied.
    private static func partition(_ device: String, info: [String: Any], drive: [String: Any]) -> EFIPartition? {
        // TotalSize is the smaller size of the file system while the partition is mounted.
        guard let uuid = info["DiskUUID"] as? String, let size = info["IOKitSize"] as? Int else { return nil }
        let connection: EFIPartition.Connection = if drive["BusProtocol"] as? String == "USB" {
            .usb
        } else {
            drive["Internal"] as? Bool == true ? .internal : .other
        }
        return EFIPartition(
            id: PartitionID(uuid), device: device, driveName: drive["MediaName"] as? String ?? device, connection: connection, size: size,
            isMounted: !(info["MountPoint"] as? String ?? "").isEmpty
        )
    }

    private func answer(_ arguments: [String]) async throws -> [String: Any] {
        let result = try await tools.run("diskutil", arguments)
        guard let answer = try? PropertyListSerialization.propertyList(from: result.outputData, format: nil) as? [String: Any] else {
            throw ToolFailure(tool: "diskutil", result: result)
        }
        return answer
    }

    public func changes() async -> AsyncStream<Void> {
        DriveChanges.stream()
    }
}
