import EFISafeDomain
import Testing

@Suite("T1.8 Check report")
struct CheckReportTests {
    static let passedAll = Dictionary(uniqueKeysWithValues: Check.allCases.map { ($0, [Problem]()) })
    static let problems: [Problem] = [
        .fileSystemDamaged(details: "Bad FAT"),
        .notEnoughSpace(needed: 3_000_000, available: 1_000_000),
        .nameClash(EFIPath("Kexts/lilu.kext/a")),
        .copyMismatch(EFIPath("config.plist")),
        .emptyFile(EFIPath("ACPI/SSDT-EC.aml")),
        .emptyKext(EFIPath("Kexts/Lilu.kext")),
        .damagedFile(EFIPath("Kexts/Lilu.kext/Contents/MacOS/Lilu")),
        .undeclaredKext(EFIPath("Kexts/Lilu.kext")),
        .missingFile(EFIPath("Drivers/HfsPlus.efi")),
        .openCoreNotFound,
        .openCoreNotRecognized,
        .openRuntimeMismatch(EFIPath("Drivers/OpenRuntime.efi"), found: OpenCoreVersion("1.0.5"), needed: OpenCoreVersion("1.0.8")!),
        .vaultEnabled,
        .ocvalidate("Kernel->Add[0] is wrong"),
    ]

    @Test("Passes when every check ran and found nothing")
    func passes() {
        #expect(CheckReport(Self.passedAll).passed)
    }

    @Test("One problem is enough to fail", arguments: Check.allCases)
    func oneProblem(check: Check) {
        var results = Self.passedAll
        results[check] = [.vaultEnabled]
        let report = CheckReport(results)
        #expect(!report.passed)
        #expect(report.problems == [.vaultEnabled])
    }

    @Test("A check that did not run counts as failed", arguments: Check.allCases)
    func notRun(check: Check) {
        var results = Self.passedAll
        results[check] = nil
        let report = CheckReport(results)
        #expect(!report.passed)
        #expect(report.notRun == [check])
    }

    @Test("Every problem says how to fix it", arguments: problems)
    func fix(problem: Problem) {
        #expect(!problem.title.isEmpty)
        #expect(!problem.fix.isEmpty)
    }

    @Test("A problem about a file names that file", arguments: problems.filter { $0.path != nil })
    func fileName(problem: Problem) throws {
        #expect(problem.title.contains(try #require(problem.path).name))
    }

    @Test("The advice never says to put a tool or OpenCore.efi in the folder, because the app does not copy them", arguments: [
        Problem.emptyFile(EFIPath("Tools/T.efi")), .damagedFile(EFIPath("Tools/T.efi")), .missingFile(EFIPath("Tools/T.efi")),
        .emptyFile(EFIPath("OpenCore.efi")), .damagedFile(EFIPath("OpenCore.efi")),
    ])
    func adviceForUncopiedFiles(problem: Problem) {
        #expect(!problem.fix.contains("your folder"))
    }

    @Test("Blocked changes become problems")
    func blockedChanges() throws {
        let config = ConfigDeclarations(kexts: [kext("Needed.kext")])
        let plan = try ChangePlan(folder: tree(["Kexts/Extra.kext/x": "1"]), efi: tree([:]), config: config)
        #expect(plan.problems == [.undeclaredKext(EFIPath("Kexts/Extra.kext")), .missingFile(EFIPath("Kexts/Needed.kext"))])
    }
}

@Suite("T1.8 Files on the edited EFI")
struct EFIContentsCheckTests {
    static let lilu = ConfigDeclarations.Kext(bundle: EFIPath("Lilu.kext"), executable: EFIPath("Contents/MacOS/Lilu"), infoPlist: EFIPath("Contents/Info.plist"), isEnabled: true)
    let good = [
        "config.plist": "1", "Kexts/Lilu.kext/Contents/Info.plist": "2", "Kexts/Lilu.kext/Contents/MacOS/Lilu": "3",
        "ACPI/A.aml": "4", "Drivers/D.efi": "5", "Tools/T.efi": "6",
    ]
    let config = ConfigDeclarations(kexts: [lilu], acpi: [file("A.aml")], drivers: [file("D.efi")], tools: [file("T.efi")])

    @Test("Nothing to report when all declared files exist")
    func complete() throws {
        #expect(try config.missingFiles(on: tree(good)).isEmpty)
    }

    @Test("Each declared file must exist", arguments: [
        "Kexts/Lilu.kext/Contents/Info.plist", "Kexts/Lilu.kext/Contents/MacOS/Lilu", "ACPI/A.aml", "Drivers/D.efi", "Tools/T.efi",
    ])
    func missing(path: String) throws {
        var files = good
        files[path] = nil
        #expect(try config.missingFiles(on: tree(files)) == [.missingFile(EFIPath(path))])
    }

    @Test("Disabled entries may be missing")
    func disabled() throws {
        let config = ConfigDeclarations(kexts: [kext("A.kext", enabled: false)], acpi: [file("a", enabled: false)], drivers: [file("d", enabled: false)], tools: [file("t", enabled: false)])
        #expect(try config.missingFiles(on: tree([:])).isEmpty)
    }

    @Test("Empty files that are used are a problem", arguments: [
        "config.plist", "OpenCore.efi", "ACPI/A.aml", "Drivers/D.efi", "Tools/T.efi",
        "Kexts/Lilu.kext/Contents/Info.plist", "Kexts/Lilu.kext/Contents/MacOS/Lilu",
    ])
    func empty(path: String) throws {
        var files = good
        files[path] = FileDigest.emptyFile.description
        #expect(try config.emptyFiles(on: tree(files)) == [.emptyFile(EFIPath(path))])
        #expect(try config.unusedEmptyFiles(on: tree(files)).isEmpty)
    }

    @Test("Empty files that config.plist does not mention are only worth a warning", arguments: [
        "ACPI/SSDT-OLD.aml", "Drivers/Old/Other.EFI", "Tools/Other.efi",
    ])
    func unused(path: String) throws {
        let files = try tree(good.merging([path: FileDigest.emptyFile.description]) { $1 })
        #expect(config.emptyFiles(on: files).isEmpty)
        #expect(config.unusedEmptyFiles(on: files) == [EFIPath(path)])
    }

    @Test("A disabled entry still counts as mentioned")
    func disabledButEmpty() throws {
        let config = ConfigDeclarations(acpi: [file("off.aml", enabled: false)])
        #expect(try config.emptyFiles(on: tree(["ACPI/OFF.aml": FileDigest.emptyFile.description])) == [.emptyFile(EFIPath("ACPI/off.aml"))])
    }

    @Test("Other empty files are harmless")
    func harmless() throws {
        let files = try tree(good.merging(["Resources/Audio/x.txt": FileDigest.emptyFile.description]) { $1 })
        #expect(files.emptyFiles.isEmpty)
        #expect(config.emptyFiles(on: files).isEmpty)
        #expect(config.unusedEmptyFiles(on: files).isEmpty)
    }

    @Test("A kext folder without Info.plist is an empty kext, also inside another kext")
    func emptyKext() throws {
        let inner = "Kexts/Lilu.kext/Contents/PlugIns/P.kext"
        #expect(try config.emptyFiles(on: tree(good.merging(["Kexts/Old.kext/": ""]) { $1 })) == [.emptyKext(EFIPath("Kexts/Old.kext"))])
        #expect(try config.emptyFiles(on: tree(good.merging([inner + "/Contents/MacOS/P": "7"]) { $1 })) == [.emptyKext(EFIPath(inner))])
    }
}

@Suite("T1.9 OpenRuntime.efi")
struct OpenRuntimeTests {
    static let v107 = OpenCoreVersion("1.0.7")!
    static let v108 = OpenCoreVersion("1.0.8")!
    let catalog = ReleaseCatalog([
        .init(version: OpenCoreVersion("1.0.6")!, type: .release, openCore: FileDigest("a6"), openRuntime: FileDigest("b1")),
        .init(version: v107, type: .release, openCore: FileDigest("a7"), openRuntime: FileDigest("b2")),
        .init(version: v108, type: .release, openCore: FileDigest("a8"), openRuntime: FileDigest("b2")),
        .init(version: v108, type: .debug, openCore: FileDigest("d8"), openRuntime: FileDigest("b3")),
    ])
    let config = ConfigDeclarations(drivers: [file("OpenRuntime.efi")])
    let path = EFIPath("Drivers/OpenRuntime.efi")

    private func problems(_ files: [String: String], _ config: ConfigDeclarations) throws -> [Problem] {
        try catalog.openRuntimeProblems(on: tree(files), config: config, openCore: Self.v108)
    }

    @Test("The same version is accepted, even if older releases ship the same file", arguments: ["b2", "b3"])
    func same(digest: String) throws {
        #expect(try problems(["Drivers/OpenRuntime.efi": digest], config).isEmpty)
    }

    @Test("Another version is blocked and named")
    func other() throws {
        #expect(try problems(["Drivers/OpenRuntime.efi": "b1"], config) == [.openRuntimeMismatch(path, found: OpenCoreVersion("1.0.6"), needed: Self.v108)])
    }

    @Test("An unknown file is blocked")
    func unknown() throws {
        #expect(try problems(["Drivers/OpenRuntime.efi": "ff"], config) == [.openRuntimeMismatch(path, found: nil, needed: Self.v108)])
    }

    @Test("It does not matter when OpenCore does not load it")
    func notLoaded() throws {
        #expect(try problems(["Drivers/OpenRuntime.efi": "ff"], ConfigDeclarations()).isEmpty)
        #expect(try problems(["Drivers/OpenRuntime.efi": "ff"], ConfigDeclarations(drivers: [file("OpenRuntime.efi", enabled: false)])).isEmpty)
    }

    @Test("It is also checked in a subfolder and in any letter case")
    func subfolder() throws {
        let config = ConfigDeclarations(drivers: [file("Core/openruntime.EFI")])
        #expect(try problems(["Drivers/Core/OpenRuntime.efi": "b1"], config).count == 1)
    }

    @Test("A missing file is left to the check for missing files")
    func missing() throws {
        #expect(try problems([:], config).isEmpty)
    }
}
