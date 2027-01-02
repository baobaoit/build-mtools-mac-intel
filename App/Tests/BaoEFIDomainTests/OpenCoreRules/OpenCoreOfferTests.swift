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

@Suite("T10.2 The choice to use OpenCore.efi of the folder")
struct OpenCoreChoiceTests {
    private let chosen = OpenCoreChoice.useFolder(FileDigest("a9"))

    private func now(_ choice: OpenCoreChoice, _ folder: FolderOpenCore, resources: UnusableFile? = nil) -> OpenCoreChoice {
        choice.valid(for: catalog.offer(onEFI: FileDigest("a8"), inFolder: folder, resources: resources), folder)
    }

    @Test("It stays as long as the file is the same and can be used")
    func stays() {
        #expect(now(chosen, .file(FileDigest("a9"))) == chosen)
        #expect(now(.useFolder(FileDigest("d8")), .file(FileDigest("d8"))) == .useFolder(FileDigest("d8")))
        #expect(now(.keep, .file(FileDigest("a9"))) == .keep)
    }

    @Test("Another file in the folder ends it, even if that one could be used too", arguments: ["d9", "a7", "ff"])
    func otherFile(digest: String) {
        #expect(now(chosen, .file(FileDigest(digest))) == .keep)
    }

    @Test("It ends when the file cannot be used any more")
    func notOffered() {
        #expect(now(chosen, .none) == .keep)
        #expect(now(chosen, .unusable(.damaged)) == .keep)
        #expect(now(chosen, .file(FileDigest("a9")), resources: image) == .keep)
        #expect(now(.useFolder(FileDigest("a7")), .file(FileDigest("a7"))) == .keep, "an older version")
        #expect(now(.useFolder(FileDigest("a8")), .file(FileDigest("a8"))) == .keep, "nothing to change")
    }
}

@Suite("T10.6 Advice when the folder has a newer OpenCore")
struct UpgradeAdviceTests {
    private static let v107 = OpenCoreVersion("1.0.7")!, v109 = OpenCoreVersion("1.0.9")!
    private static let runtime = EFIPath("Drivers/OpenRuntime.efi")

    @Test("Only a newer version that was not chosen", arguments: OpenCoreOfferTests.rows)
    func canUpgrade(row: OpenCoreOfferTests.Row) {
        let isNewer = if case .upgrade = row.result { true } else { false }
        #expect(row.result.canUpgrade(from: .keep) == isNewer)
        #expect(!row.result.canUpgrade(from: .useFolder(FileDigest("a9"))))
    }

    @Test("Upgrading comes first if it can solve the problem", arguments: [
        (Problem.unusedKeys([.init(name: "HideVerbose", places: [ConfigSection("UEFI", "Drivers")])], openCore: v107),
         "UEFI → Drivers. Choose Use folder for OpenCore.efi to upgrade, or remove the key."),
        (.unusedKeys([.init(name: "A", places: [ConfigSection("UEFI")]), .init(name: "B", places: [ConfigSection("Misc")])], openCore: v107),
         "A (UEFI) and B (Misc). Choose Use folder for OpenCore.efi to upgrade, or remove the keys."),
        (.openRuntimeMismatch(runtime, found: v109, needed: v107), "Choose Use folder for OpenCore.efi to upgrade, or use OpenRuntime.efi from the 1.0.7 download."),
        (.ocvalidate("X"), "Choose Use folder for OpenCore.efi to upgrade, or correct this setting in config.plist, then choose Reload."),
    ])
    func upgradeFirst(problem: Problem, fix: String) {
        #expect(problem.fix(canUpgrade: true) == fix)
        #expect(!problem.fix(canUpgrade: false).contains("upgrade"))
        #expect(problem.fix == problem.fix(canUpgrade: false))
    }

    @Test("An upgrade does not help with anything else", arguments: CheckReportTests.problems.filter {
        switch $0 { case .unusedKeys, .openRuntimeMismatch, .ocvalidate: false; default: true }
    })
    func sameAdvice(problem: Problem) {
        #expect(problem.fix(canUpgrade: true) == problem.fix)
    }

    @Test("The app no longer says that it does not replace OpenCore.efi", arguments: [Problem.emptyFile(file), .damagedFile(file), .missingFile(file)])
    func damagedOpenCore(problem: Problem) {
        #expect(problem.fix == "Restore a backup in which OpenCore works.")
    }
}
