import BaoEFIDomain

extension EFIPartition {
    static let ssd = EFIPartition(id: PartitionID("AAAA-1"), device: "disk0s1", driveName: "Internal SSD", connection: .internal, size: 200, isMounted: false)
    static let usb = EFIPartition(id: PartitionID("BBBB-2"), device: "disk4s1", driveName: "USB Drive", connection: .usb, size: 200, isMounted: false)
}

extension Backup {
    static func sample(of partition: EFIPartition = .ssd, isKnownGood: Bool = false) -> Backup {
        Backup(id: "2026-12-24", partition: partition.id, size: partition.size, digest: FileDigest("0123"), createdAt: Timestamp(secondsSince1970: 1_798_000_000), isKnownGood: isKnownGood)
    }
}

extension CheckReport {
    static let allPassed = CheckReport(Dictionary(uniqueKeysWithValues: Check.allCases.map { ($0, []) }))
}

extension WriteOutcome.Reason {
    static let all: [Self] = [.blocked, .changed, .busy, .cancelled, .appClosed, .refused("Empty kext: A"), .other]
}
