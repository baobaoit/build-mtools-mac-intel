import BaoEFIDomain
import BaoEFIInfrastructure
import Foundation
import Testing

/// Answers of `diskutil`, with the same structure as on macOS 26. The real one is used by DiskImageTests.
enum Diskutil {
    struct Disk {
        var id: String
        var name: String
        var bus: String
        var isInternal: Bool
        var partitions: [Partition]
    }

    struct Partition {
        var content: String
        var uuid: String?
        var mountPoint = ""
    }

    static func list(_ disks: [Disk]) throws -> String {
        // A drive with APFS also shows up as a second disk, without partitions of its own.
        let apfs: [String: Any] = ["Content": "EF57347C-0000-11AA-AA11-00306543ECAC", "DeviceIdentifier": "disk9", "APFSVolumes": [["DeviceIdentifier": "disk9s1", "VolumeName": "Macintosh HD"]], "Partitions": [Any]()]
        let all = disks.map { disk -> [String: Any] in
            ["Content": "GUID_partition_scheme", "DeviceIdentifier": disk.id, "Partitions": disk.partitions.enumerated().map { index, partition -> [String: Any] in
                var entry: [String: Any] = ["Content": partition.content, "DeviceIdentifier": "\(disk.id)s\(index + 1)", "Size": 209_715_200]
                entry["DiskUUID"] = partition.uuid
                return entry
            }]
        }
        return try xml(["AllDisksAndPartitions": all + [apfs], "WholeDisks": disks.map(\.id)])
    }

    /// The answers to `diskutil info -plist`, by device.
    static func info(_ disks: [Disk]) throws -> [String: String] {
        var result: [String: String] = [:]
        for disk in disks {
            result[disk.id] = try xml(["DeviceIdentifier": disk.id, "MediaName": disk.name, "BusProtocol": disk.bus, "Internal": disk.isInternal, "WholeDisk": true])
            for (index, partition) in disk.partitions.enumerated() {
                var info: [String: Any] = ["Content": partition.content, "DeviceIdentifier": "\(disk.id)s\(index + 1)", "IOKitSize": 209_715_200, "TotalSize": 206_472_704, "MountPoint": partition.mountPoint, "MediaName": "EFI System Partition"]
                info["DiskUUID"] = partition.uuid
                result["\(disk.id)s\(index + 1)"] = try xml(info)
            }
        }
        return result
    }

    private static func xml(_ value: [String: Any]) throws -> String {
        String(decoding: try PropertyListSerialization.data(fromPropertyList: value, format: .xml, options: 0), as: UTF8.self)
    }
}

@Suite("T3.3 Finding EFI partitions", .enabled(if: StandIns.isSupported))
struct PartitionTests {
    let mac: StandIns
    var source: DiskutilPartitions { DiskutilPartitions(tools: mac.tools) }
    init() throws { mac = try StandIns() }

    static let ssd = Diskutil.Disk(id: "disk0", name: "Samsung SSD 970 EVO", bus: "PCI-Express", isInternal: true, partitions: [
        .init(content: "EFI", uuid: "AAAA-1"), .init(content: "Apple_APFS", uuid: "AAAA-2"),
    ])
    static let usb = Diskutil.Disk(id: "disk4", name: "SanDisk Ultra", bus: "USB", isInternal: false, partitions: [
        .init(content: "EFI", uuid: "BBBB-1", mountPoint: "/Volumes/EFI"), .init(content: "Apple_HFS", uuid: "BBBB-2"),
    ])

    private func connect(_ disks: [Diskutil.Disk]) throws {
        try mac.put(Diskutil.list(disks), at: "diskutil/list")
        for (device, answer) in try Diskutil.info(disks) { try mac.put(answer, at: "diskutil/\(device)") }
        try mac.fake("diskutil", "case \"$1\" in list) cat '\(mac.folder.path)/diskutil/list' ;; info) cat \"\(mac.folder.path)/diskutil/$3\" 2>/dev/null || exit 1 ;; esac")
    }

    @Test("The EFI partitions of an internal drive and a USB drive")
    func finds() async throws {
        try connect([Self.ssd, Self.usb])
        #expect(try await source.partitions() == [
            EFIPartition(id: PartitionID("AAAA-1"), device: "disk0s1", driveName: "Samsung SSD 970 EVO", connection: .internal, size: 209_715_200, isMounted: false),
            EFIPartition(id: PartitionID("BBBB-1"), device: "disk4s1", driveName: "SanDisk Ultra", connection: .usb, size: 209_715_200, isMounted: true),
        ])
    }

    @Test("A drive that is neither internal nor USB", arguments: ["SATA", "Thunderbolt", "Disk Image"])
    func other(bus: String) async throws {
        var disk = Self.ssd
        disk.bus = bus
        disk.isInternal = false
        try connect([disk])
        #expect(try await source.partitions().map(\.connection) == [.other])
    }

    @Test("A cloned drive is listed twice, so that it can be locked")
    func clone() async throws {
        var clone = Self.ssd
        clone.id = "disk5"
        try connect([Self.ssd, clone])
        #expect(PartitionList(try await source.partitions()).entries.map { $0.lock != nil } == [true, true])
    }

    @Test("No EFI partition, or one without a UUID, which cannot be recognized again")
    func none() async throws {
        var old = Self.usb
        old.partitions = [.init(content: "EFI", uuid: nil), .init(content: "Windows_FAT_32", uuid: nil)]
        try connect([old])
        #expect(try await source.partitions().isEmpty)
        try connect([])
        #expect(try await source.partitions().isEmpty)
    }

    @Test("A drive that is removed while it is being looked at is left out")
    func removed() async throws {
        try connect([Self.ssd, Self.usb])
        try mac.sh("rm diskutil/disk4*")
        #expect(try await source.partitions().map(\.device) == ["disk0s1"])
    }

    @Test("If diskutil fails, that is an error and not an empty list")
    func fails() async throws {
        try mac.fake("diskutil", "exit 1")
        await #expect(throws: ToolFailure.self) { try await source.partitions() }
        try mac.fake("diskutil", "echo nonsense")
        await #expect(throws: ToolFailure.self) { try await source.partitions() }
    }
}
