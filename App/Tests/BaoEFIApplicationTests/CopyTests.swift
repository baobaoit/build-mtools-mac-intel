import BaoEFIApplication
import BaoEFIDomain
@testable import BaoEFITestSupport
import Testing

@Suite("T2.2 List partitions")
struct ListPartitionsTests {
    let mac = FakeMac()
    var list: ListPartitions { ListPartitions(source: mac, time: mac) }

    @Test("Lists the connected drives and tells when")
    func now() async throws {
        await mac.set { $0.connected = [.ssd] }
        let drives = try await list()
        #expect(drives.partitions.entries.map(\.partition) == [.ssd])
        #expect(drives.listedAt == Timestamp(secondsSince1970: 1_798_000_000))
    }

    @Test("Reports when to look again, also after a list that failed")
    func changes() async throws {
        var changes = await list.changes().makeAsyncIterator()
        await mac.connect([.ssd, .usb])
        #expect(await changes.next() != nil)
        await mac.set { $0.listFails = true }
        await #expect(throws: FakeMac.Failure()) { try await list() }
        await mac.set { $0.listFails = false }
        await mac.connect([])
        #expect(await changes.next() != nil)
        #expect(try await list().partitions.entries.isEmpty)
    }
}

@Suite("T2.3 Copy EFI")
struct CopyEFITests {
    let mac = FakeMac()
    var copyEFI: CopyEFI { CopyEFI(partitions: mac, device: mac, backups: mac, images: mac, time: mac) }

    @Test("Makes a dated backup and opens a session for that partition")
    func success() async throws {
        await mac.set { $0.efi = ["OpenCore.efi": "a8"] }
        let copied = try await copyEFI(EFIPartition.ssd.id)
        #expect(await mac.calls == ["new draft", "copy disk0s1", "save draft"])
        #expect(await mac.saved == [copied.session.backup])
        #expect(copied.session.backup.createdAt == Timestamp(secondsSince1970: 1_798_000_000))
        #expect(copied.session.backup.digest == FileDigest("0123"))
        #expect(copied.session.partition == EFIPartition.ssd.id)
        #expect(copied.warnings.isEmpty)
    }

    @Test("Any failure while copying leaves no backup behind", arguments: [CopyFailure.cancelled, .notEnoughDiskSpace, .unstableReads, .other("x")])
    func failure(failure: CopyFailure) async throws {
        await mac.set { $0.copyFailure = failure }
        await #expect(throws: failure) { try await copyEFI(EFIPartition.ssd.id) }
        #expect(await mac.calls == ["new draft", "copy disk0s1", "discard draft"])
        #expect(await mac.saved.isEmpty)
    }

    @Test("A failure while saving leaves no backup behind")
    func saveFails() async throws {
        await mac.set { $0.saveFails = true }
        await #expect(throws: FakeMac.Failure()) { try await copyEFI(EFIPartition.ssd.id) }
        #expect(await mac.calls.last == "discard draft")
    }

    @Test("Empty kexts that are already on the EFI are a warning, not an error")
    func warnings() async throws {
        await mac.set { $0.efi = ["Kexts/Lilu.kext/": ""] }
        #expect(try await copyEFI(EFIPartition.ssd.id).warnings == [.emptyKext(EFIPath("Kexts/Lilu.kext"))])
    }

    @Test("An EFI whose files cannot be read is still backed up")
    func unreadable() async throws {
        await mac.set { $0.efiUnreadable = true }
        let copied = try await copyEFI(EFIPartition.ssd.id)
        #expect(copied.warnings.count == 1)
        #expect(await mac.saved.count == 1)
    }

    @Test("Refuses a partition that is gone or shares its UUID")
    func unavailable() async throws {
        await mac.set { $0.connected = [.usb] }
        await #expect(throws: WriteRefusal.notConnected) { try await copyEFI(EFIPartition.ssd.id) }
        var clone = EFIPartition.usb
        clone.id = EFIPartition.ssd.id
        await mac.set { [clone] in $0.connected = [.ssd, clone] }
        await #expect(throws: WriteRefusal.sharedID) { try await copyEFI(EFIPartition.ssd.id) }
        #expect(await mac.calls.isEmpty)
    }
}

@Suite("T2.4 Prepare OpenCore")
struct PrepareOpenCoreTests {
    let mac = FakeMac()
    let build = OpenCoreBuild(version: OpenCoreVersion("1.0.8")!, type: .release)
    var prepare: PrepareOpenCore { PrepareOpenCore(images: mac, releases: mac, validator: mac) }

    @Test("Downloads the matching ocvalidate once")
    func download() async throws {
        await mac.set { $0.efi = ["OpenCore.efi": "a8"] }
        #expect(try await prepare(for: .sample()) == .ready(build))
        #expect(try await prepare(for: .sample()) == .ready(build))
        #expect(await mac.calls == ["download ocvalidate 1.0.8"])
    }

    @Test("Without a network the copy stays usable and it can be tried again", arguments: [DownloadFailure.offline, .wrongVersion])
    func offline(failure: DownloadFailure) async throws {
        await mac.set { $0.efi = ["OpenCore.efi": "a8"]; $0.downloadFailure = failure; $0.saved = [.sample()] }
        #expect(try await prepare(for: .sample()) == .validatorUnavailable(build, failure))
        #expect(await mac.saved == [.sample()])
        await mac.set { $0.downloadFailure = nil }
        #expect(try await prepare(for: .sample()) == .ready(build))
    }

    @Test("Tells a missing OpenCore from an unknown one, and downloads nothing")
    func notReady() async throws {
        #expect(try await prepare(for: .sample()) == .notInstalled)
        await mac.set { $0.efi = ["OpenCore.efi": "ff"] }
        #expect(try await prepare(for: .sample()) == .notRecognized)
        #expect(await mac.calls.isEmpty)
    }

    @Test("A recent release is recognized after looking for new ones")
    func newRelease() async throws {
        await mac.set { $0.efi = ["OpenCore.efi": "a9"]; $0.newReleases = [.v109] }
        #expect(try await prepare(for: .sample()) == .notRecognized)
        #expect(try await prepare(for: .sample(), lookForNewReleases: true) == .ready(OpenCoreBuild(version: OpenCoreVersion("1.0.9")!, type: .release)))
    }
}
