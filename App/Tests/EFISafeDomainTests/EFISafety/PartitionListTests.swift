import EFISafeDomain
import Testing

@Suite("T1.1 Partitions")
struct PartitionListTests {
    let ssd = EFIPartition(id: PartitionID("AAAA-1"), device: "disk0s1", driveName: "Internal SSD", connection: .internal, size: 209_715_200, isMounted: false)
    let usb = EFIPartition(id: PartitionID("BBBB-2"), device: "disk4s1", driveName: "USB Drive", connection: .usb, size: 209_715_200, isMounted: false)

    @Test("A partition stays the same when macOS gives it another device name")
    func identityIsTheUUID() {
        var renamed = ssd
        renamed.device = "disk1s1"
        #expect(renamed.isSamePartition(as: ssd))
        #expect(!usb.isSamePartition(as: ssd))
    }

    @Test("UUIDs are compared without regard to letter case")
    func uuidCase() {
        #expect(PartitionID("aaaa-1") == PartitionID("AAAA-1"))
    }

    @Test("Partitions with different UUIDs can be used")
    func normalList() {
        let list = PartitionList([ssd, usb])
        #expect(list.entries.map(\.partition) == [ssd, usb])
        #expect(list.entries.allSatisfy { $0.lock == nil })
    }

    @Test("Both partitions are locked when they share a UUID, others are not")
    func clonedDrive() {
        var clone = usb
        clone.id = ssd.id
        clone.device = "disk5s1"
        let list = PartitionList([ssd, usb, clone])
        #expect(list.entry(forDevice: "disk0s1")?.lock == .sharedID(devices: ["disk0s1", "disk5s1"]))
        #expect(list.entry(forDevice: "disk5s1")?.lock == .sharedID(devices: ["disk0s1", "disk5s1"]))
        #expect(list.entry(forDevice: "disk4s1")?.lock == nil)
    }
}
