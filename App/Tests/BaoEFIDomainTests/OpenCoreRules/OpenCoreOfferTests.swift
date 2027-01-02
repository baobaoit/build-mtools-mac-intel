import BaoEFIDomain
import Testing

/// Digests are made up: "a9" is OpenCore.efi 1.0.9 RELEASE, "d9" the same as DEBUG.
private let catalog = ReleaseCatalog([("0.9.8", "98"), ("0.9.9", "99"), ("1.0.0", "a0"), ("1.0.7", "a7"), ("1.0.8", "a8"), ("1.0.9", "a9")].map {
    .init(version: OpenCoreVersion($0)!, type: .release, openCore: FileDigest($1), openRuntime: FileDigest("r" + $1))
} + [("1.0.8", "d8"), ("1.0.9", "d9")].map {
    .init(version: OpenCoreVersion($0)!, type: .debug, openCore: FileDigest($1), openRuntime: FileDigest("r" + $1))
})
private func build(_ version: String, _ type: OpenCoreBuild.BuildType = .release) -> OpenCoreBuild { OpenCoreBuild(version: OpenCoreVersion(version)!, type: type) }
private let file = EFIPath("OpenCore.efi"), image = UnusableFile(EFIPath("Resources/Image/Link.icns"), .link)

@Suite("T10.1 Whether OpenCore.efi of the folder can be used")
struct OpenCoreOfferTests {
    struct Row: CustomTestStringConvertible {
        let onEFI: String
        let inFolder: FolderOpenCore
        var resources: UnusableFile?
        let result: OpenCoreOffer
        var testDescription: String { "EFI \(onEFI), folder \(inFolder), resources \(String(describing: resources?.reason)): \(result)" }
    }

    static let rows = [
        Row(onEFI: "a8", inFolder: .none, result: .notInFolder),
        Row(onEFI: "a8", inFolder: .file(FileDigest("a8")), result: .same),
        Row(onEFI: "a8", inFolder: .file(FileDigest("a9")), result: .upgrade(build("1.0.9"))),
        Row(onEFI: "a8", inFolder: .file(FileDigest("d9")), result: .upgrade(build("1.0.9", .debug))),
        Row(onEFI: "a8", inFolder: .file(FileDigest("d8")), result: .otherBuild(build("1.0.8", .debug))),
        Row(onEFI: "a8", inFolder: .file(FileDigest("a7")), result: .older(OpenCoreVersion("1.0.7")!)),
        Row(onEFI: "a8", inFolder: .file(FileDigest("ff")), result: .notRecognized),
        Row(onEFI: "a8", inFolder: .file(FileDigest("a9")), resources: image, result: .unusable(image)),
        Row(onEFI: "a8", inFolder: .file(FileDigest("d8")), resources: image, result: .unusable(image)),
        Row(onEFI: "a8", inFolder: .file(FileDigest("a8")), resources: image, result: .same),
        Row(onEFI: "a8", inFolder: .none, resources: image, result: .notInFolder),
        Row(onEFI: "a8", inFolder: .file(FileDigest("a7")), resources: image, result: .older(OpenCoreVersion("1.0.7")!)),
        // The oldest version that can be upgraded.
        Row(onEFI: "a0", inFolder: .file(FileDigest("a9")), result: .upgrade(build("1.0.9"))),
        Row(onEFI: "99", inFolder: .file(FileDigest("a9")), result: .tooOldOnEFI),
        Row(onEFI: "99", inFolder: .file(FileDigest("98")), result: .tooOldOnEFI),
        Row(onEFI: "99", inFolder: .file(FileDigest("ff")), result: .tooOldOnEFI),
        Row(onEFI: "99", inFolder: .unusable(.damaged), result: .tooOldOnEFI),
        Row(onEFI: "99", inFolder: .file(FileDigest("99")), result: .same),
        Row(onEFI: "ff", inFolder: .file(FileDigest("a9")), result: .notRecognized),
    ] + [.empty, .damaged, .link, .unreadable].map { Row(onEFI: "a8", inFolder: .unusable($0), result: .unusable(UnusableFile(file, $0))) }

    @Test("Every row of the table, with one reason at a time", arguments: rows)
    func table(row: Row) {
        #expect(catalog.offer(onEFI: FileDigest(row.onEFI), inFolder: row.inFolder, resources: row.resources) == row.result)
    }

    @Test("Only a newer version or another build can be chosen", arguments: rows)
    func choice(row: Row) {
        let isOffered = switch row.result { case .upgrade, .otherBuild: true; default: false }
        #expect(row.result.canBeChosen == isOffered)
    }
}
