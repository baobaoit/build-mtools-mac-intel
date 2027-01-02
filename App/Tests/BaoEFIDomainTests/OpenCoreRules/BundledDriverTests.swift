import BaoEFIDomain
import Testing

private let v102 = OpenCoreVersion("1.0.2")!, v107 = OpenCoreVersion("1.0.7")!, v108 = OpenCoreVersion("1.0.8")!, v109 = OpenCoreVersion("1.0.9")!
private func drivers(_ digests: [String: String]) -> [EFIPath: FileDigest] {
    Dictionary(uniqueKeysWithValues: digests.map { (EFIPath($0), FileDigest($1)) })
}

/// Digests are made up: "c7" is OpenCanopy.efi of 1.0.7. OpenRuntime.efi of 1.0.8 and 1.0.9 is the same file, as in reality.
private let catalog = ReleaseCatalog([
    .init(version: OpenCoreVersion("0.9.9")!, type: .release, openCore: FileDigest("99"), openRuntime: FileDigest("r9")),
    .init(version: v102, type: .release, openCore: FileDigest("a2"), openRuntime: FileDigest("r2"), drivers: drivers(["OpenRuntime.efi": "r2", "OpenCanopy.efi": "c2"])),
    .init(version: OpenCoreVersion("1.0.5")!, type: .release, openCore: FileDigest("a5"), openRuntime: FileDigest("r5"), drivers: drivers(["OpenRuntime.efi": "r5", "OpenNetworkBoot.efi": "n5"])),
    .init(version: v107, type: .release, openCore: FileDigest("a7"), openRuntime: FileDigest("r7"), drivers: drivers(["OpenRuntime.efi": "r7", "OpenCanopy.efi": "c7"])),
    .init(version: v108, type: .release, openCore: FileDigest("a8"), openRuntime: FileDigest("r8"), drivers: drivers(["OpenRuntime.efi": "r8", "OpenCanopy.efi": "c8"])),
    .init(version: v109, type: .release, openCore: FileDigest("a9"), openRuntime: FileDigest("r8"), drivers: drivers(["OpenRuntime.efi": "r8", "OpenCanopy.efi": "c9", "ResetNvramEntry.efi": "e9"])),
    .init(version: v109, type: .debug, openCore: FileDigest("d9"), openRuntime: FileDigest("rd"), drivers: drivers(["OpenRuntime.efi": "rd", "OpenCanopy.efi": "cd"])),
])

@Suite("T10.3 Drivers that come with OpenCore")
struct BundledDriverTests {
    enum Result { case fine, problem, warning }

    struct Row: CustomTestStringConvertible {
        let driver: String
        let digest: String
        var openCore = "1.0.9"
        /// The version that is named. Nil if the file is not from any release.
        var found: OpenCoreVersion?
        let upgrade: Result
        let keep: Result
        var testDescription: String { "\(driver) \(digest) with \(openCore)" }
    }

    static let rows = [
        Row(driver: "OpenRuntime.efi", digest: "r7", found: v107, upgrade: .problem, keep: .problem),
        Row(driver: "OpenRuntime.efi", digest: "r8", upgrade: .fine, keep: .fine),
        Row(driver: "OpenCanopy.efi", digest: "c9", upgrade: .fine, keep: .fine),
        Row(driver: "OpenCanopy.efi", digest: "c7", found: v107, upgrade: .problem, keep: .warning),
        Row(driver: "opencanopy.EFI", digest: "c7", found: v107, upgrade: .problem, keep: .warning),
        Row(driver: "Gui/OpenCanopy.efi", digest: "c7", found: v107, upgrade: .problem, keep: .warning),
        Row(driver: "ResetNvramEntry.efi", digest: "ff", upgrade: .problem, keep: .warning),
        Row(driver: "HfsPlus.efi", digest: "ff", upgrade: .fine, keep: .fine),
        // The download of 1.0.2 does not have this driver yet.
        Row(driver: "OpenNetworkBoot.efi", digest: "n5", openCore: "1.0.2", found: OpenCoreVersion("1.0.5"), upgrade: .problem, keep: .warning),
        // Its drivers are not known.
        Row(driver: "OpenCanopy.efi", digest: "c7", openCore: "0.9.9", upgrade: .fine, keep: .fine),
        Row(driver: "OpenRuntime.efi", digest: "r8", openCore: "0.9.9", found: v109, upgrade: .problem, keep: .problem),
    ]

    private func findings(_ driver: String, _ digest: String?, openCore: OpenCoreBuild, isUpgrade: Bool, enabled: Bool = true) throws -> (problems: [Problem], warnings: [Warning]) {
        let files = try tree(digest.map { ["Drivers/\(driver)": $0] } ?? [:])
        return catalog.bundledDriverFindings(on: files, config: ConfigDeclarations(drivers: [file(driver, enabled: enabled)]), openCore: openCore, isUpgrade: isUpgrade)
    }

    @Test("Every row of the table", arguments: rows, [true, false])
    func table(row: Row, isUpgrade: Bool) throws {
        let version = try #require(OpenCoreVersion(row.openCore)), path = EFIPath("Drivers/\(row.driver)")
        let result = try findings(row.driver, row.digest, openCore: OpenCoreBuild(version: version, type: .release), isUpgrade: isUpgrade)
        let expected = isUpgrade ? row.upgrade : row.keep, isRuntime = row.driver == "OpenRuntime.efi"
        let problem: Problem = isRuntime ? .openRuntimeMismatch(path, found: row.found, needed: version) : .bundledDriverMismatch(path, found: row.found, needed: version)
        #expect(result.problems == (expected == .problem ? [problem] : []))
        #expect(result.warnings == (expected == .warning ? [.bundledDriverMismatch(path, found: row.found, openCore: version)] : []))
    }

    @Test("The right version, but RELEASE instead of DEBUG or the other way round", arguments: [true, false])
    func otherBuild(isUpgrade: Bool) throws {
        for (type, other) in [(OpenCoreBuild.BuildType.release, ["OpenCanopy.efi": "cd", "OpenRuntime.efi": "rd"]), (.debug, ["OpenCanopy.efi": "c9", "OpenRuntime.efi": "r8"])] {
            let openCore = OpenCoreBuild(version: v109, type: type)
            for (driver, digest) in other {
                let result = try findings(driver, digest, openCore: openCore, isUpgrade: isUpgrade)
                #expect(result.problems.isEmpty)
                #expect(result.warnings == [.bundledDriverOfOtherBuild(EFIPath("Drivers/\(driver)"), openCore: openCore)])
            }
        }
    }

    @Test("A driver that OpenCore does not load, or that does not exist, is left to other checks", arguments: [true, false])
    func notLoaded(isUpgrade: Bool) throws {
        let openCore = OpenCoreBuild(version: v109, type: .release)
        for result in [try findings("OpenCanopy.efi", "c7", openCore: openCore, isUpgrade: isUpgrade, enabled: false), try findings("OpenCanopy.efi", nil, openCore: openCore, isUpgrade: isUpgrade)] {
            #expect(result.problems.isEmpty && result.warnings.isEmpty)
        }
    }

    @Test("The version of a driver: the one of OpenCore if the file belongs to it, otherwise the newest", arguments: [
        ("OpenRuntime.efi", "r8", "1.0.8", "1.0.8"), ("OpenRuntime.efi", "r8", "1.0.9", "1.0.9"), ("OpenRuntime.efi", "r8", "1.0.7", "1.0.9"), ("OpenRuntime.efi", "r8", nil, "1.0.9"),
        ("OpenRuntime.efi", "r9", "1.0.8", "0.9.9"), ("Gui/opencanopy.EFI", "c7", "1.0.9", "1.0.7"), ("OpenCanopy.efi", "ff", "1.0.9", nil), ("HfsPlus.efi", "c7", "1.0.9", nil),
    ] as [(String, String, String?, String?)])
    func version(driver: String, digest: String, openCore: String?, expected: String?) {
        #expect(catalog.version(ofDriver: EFIPath(driver), FileDigest(digest), openCore: openCore.flatMap(OpenCoreVersion.init))?.description == expected)
    }

    @Test("A file with the name of a bundled driver that no release has is not an official one", arguments: [
        ("OpenRuntime.efi", "ff", "1.0.9", true), ("OpenRuntime.efi", "r7", "1.0.9", false), ("OpenCanopy.efi", "ff", "1.0.9", true), ("OpenCanopy.efi", "c7", "1.0.9", false),
        ("HfsPlus.efi", "ff", "1.0.9", false),
        // Of 0.9.9, only OpenRuntime.efi is known.
        ("OpenCanopy.efi", "ff", "0.9.9", false), ("OpenRuntime.efi", "ff", "0.9.9", true),
    ])
    func unofficial(name: String, digest: String, openCore: String, expected: Bool) {
        #expect(catalog.isUnofficial(driver: EFIPath("Drivers/\(name)"), FileDigest(digest), openCore: OpenCoreVersion(openCore)!) == expected)
    }

    @Test("The texts say what is wrong and what to do")
    func texts() {
        let canopy = EFIPath("Drivers/OpenCanopy.efi"), audio = EFIPath("Drivers/AudioDxe.efi")
        let problem = Problem.bundledDriverMismatch(canopy, found: v107, needed: v109)
        #expect(problem.title == "Drivers/OpenCanopy.efi is from 1.0.7, but this EFI will use OpenCore 1.0.9")
        #expect(problem.fix == "Put OpenCanopy.efi from the OpenCore 1.0.9 download into Drivers, then choose Reload.")
        #expect(Problem.bundledDriverMismatch(audio, found: nil, needed: v109).title == "Drivers/AudioDxe.efi is not from OpenCore 1.0.9")
        #expect(Warning.bundledDriverMismatch(canopy, found: v109, openCore: v107).text == "Drivers/OpenCanopy.efi is from 1.0.9. OpenCore 1.0.7 may show its boot menu wrongly.")
        #expect(Warning.bundledDriverMismatch(audio, found: v109, openCore: v107).text == "Drivers/AudioDxe.efi is from 1.0.9. It may not work with OpenCore 1.0.7.")
        #expect(Warning.bundledDriverMismatch(audio, found: nil, openCore: v107).text == "Drivers/AudioDxe.efi is not from an official release. It may not work with OpenCore 1.0.7.")
        let other = Warning.bundledDriverOfOtherBuild(audio, openCore: .init(version: v109, type: .release))
        #expect(other.text == "Drivers/AudioDxe.efi is DEBUG, but OpenCore 1.0.9 is RELEASE. It is best to take both from the same download.")
        #expect(other.path == audio)
    }
}
