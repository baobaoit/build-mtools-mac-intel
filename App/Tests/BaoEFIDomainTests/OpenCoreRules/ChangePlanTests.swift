import BaoEFIDomain
import Testing

private func plan(folder: [String: String], efi: [String: String], _ config: ConfigDeclarations) throws -> ChangePlan {
    try ChangePlan(folder: tree(folder), efi: tree(efi), config: config)
}

private extension ChangePlan {
    func action(_ path: String) -> Action? { changes.first { $0.path == EFIPath(path) }?.action }
}

@Suite("T1.5 Kext rules (docs/PLAN.md, section 4)")
struct KextRuleTests {
    struct Row: CustomTestStringConvertible {
        let inFolder: String?
        let declared: Bool
        let onEFI: String?
        let result: ChangePlan.Action
        var testDescription: String { "folder \(inFolder ?? "–"), declared \(declared), EFI \(onEFI ?? "–")" }
    }

    @Test("Every row of the table", arguments: [
        Row(inFolder: "new", declared: true, onEFI: nil, result: .add),
        Row(inFolder: "new", declared: true, onEFI: "old", result: .update),
        Row(inFolder: "same", declared: true, onEFI: "same", result: .unchanged),
        Row(inFolder: nil, declared: true, onEFI: "old", result: .keep),
        Row(inFolder: nil, declared: false, onEFI: "old", result: .remove),
        Row(inFolder: "new", declared: false, onEFI: nil, result: .blocked(.notDeclared)),
        Row(inFolder: "new", declared: false, onEFI: "old", result: .blocked(.notDeclared)),
        Row(inFolder: "same", declared: false, onEFI: "same", result: .blocked(.notDeclared)),
        Row(inFolder: nil, declared: true, onEFI: nil, result: .blocked(.missing)),
    ])
    func table(row: Row) throws {
        let path = "Kexts/Lilu.kext/Contents/MacOS/Lilu"
        let plan = try plan(
            folder: row.inFolder.map { [path: $0] } ?? [:],
            efi: row.onEFI.map { [path: $0] } ?? [:],
            ConfigDeclarations(kexts: row.declared ? [kext("Lilu.kext")] : [])
        )
        #expect(plan.changes == [.init(path: EFIPath("Kexts/Lilu.kext"), action: row.result)])
    }

    @Test("A disabled kext is copied or kept like any other, but may be missing")
    func disabled() throws {
        let config = ConfigDeclarations(kexts: [kext("A.kext", enabled: false), kext("B.kext", enabled: false), kext("C.kext", enabled: false)])
        let plan = try plan(folder: ["Kexts/A.kext/x": "1"], efi: ["Kexts/B.kext/x": "1"], config)
        #expect(plan.changes == [
            .init(path: EFIPath("Kexts/A.kext"), action: .add),
            .init(path: EFIPath("Kexts/B.kext"), action: .keep),
        ])
    }

    @Test("A file left over on the EFI makes the kext different")
    func leftover() throws {
        let plan = try plan(folder: ["Kexts/A.kext/x": "1"], efi: ["Kexts/A.kext/x": "1", "Kexts/A.kext/old": "2"], ConfigDeclarations(kexts: [kext("A.kext")]))
        #expect(plan.action("Kexts/A.kext") == .update)
    }

    @Test("An empty kext in the folder is not mistaken for a missing one")
    func empty() throws {
        let plan = try plan(folder: ["Kexts/A.kext/": ""], efi: ["Kexts/A.kext/x": "1"], ConfigDeclarations(kexts: [kext("A.kext")]))
        #expect(plan.action("Kexts/A.kext") == .update)
    }

    @Test("Files next to the kexts are not treated as kexts")
    func looseFiles() throws {
        let plan = try plan(folder: ["Kexts/Notes.txt": "1"], efi: ["Kexts/Old.txt": "1"], ConfigDeclarations())
        #expect(plan.changes.isEmpty)
        #expect(plan.ignored == [EFIPath("Kexts/Notes.txt")])
    }

    @Test("A path that leads out of the Kexts folder is never followed")
    func outside() throws {
        let plan = try plan(folder: ["OpenCore.efi": "1"], efi: ["OpenCore.efi": "2"], ConfigDeclarations(kexts: [kext("../OpenCore.efi")]))
        #expect(plan.changes == [.init(path: EFIPath("Kexts/../OpenCore.efi"), action: .blocked(.missing))])
    }
}

@Suite("T1.6 ACPI and Drivers rules")
struct FileRuleTests {
    static func config(_ folder: String, _ files: [ConfigDeclarations.File]) -> ConfigDeclarations {
        folder == "ACPI" ? ConfigDeclarations(acpi: files) : ConfigDeclarations(drivers: files)
    }

    @Test("Declared files are copied, extra files are not", arguments: ["ACPI", "Drivers"])
    func declaredOnly(folder: String) throws {
        let plan = try plan(
            folder: ["\(folder)/new": "1", "\(folder)/changed": "2", "\(folder)/same": "3", "\(folder)/extra": "4"],
            efi: ["\(folder)/changed": "0", "\(folder)/same": "3", "\(folder)/kept": "5"],
            Self.config(folder, ["new", "changed", "same", "kept"].map { file($0) })
        )
        #expect(plan.action("\(folder)/new") == .add)
        #expect(plan.action("\(folder)/changed") == .update)
        #expect(plan.action("\(folder)/same") == .unchanged)
        #expect(plan.action("\(folder)/kept") == .keep)
        #expect(plan.action("\(folder)/extra") == nil)
        #expect(plan.ignored == [EFIPath("\(folder)/extra")])
    }

    @Test("Nothing is ever removed", arguments: ["ACPI", "Drivers"])
    func neverRemoved(folder: String) throws {
        #expect(try plan(folder: [:], efi: ["\(folder)/old": "1"], ConfigDeclarations()).changes.isEmpty)
    }

    @Test("A declared file must exist, unless it is disabled", arguments: ["ACPI", "Drivers"])
    func missing(folder: String) throws {
        let plan = try plan(folder: [:], efi: [:], Self.config(folder, [file("on"), file("off", enabled: false)]))
        #expect(plan.changes == [.init(path: EFIPath("\(folder)/on"), action: .blocked(.missing))])
    }
}

@Suite("T1.7 Change plan")
struct ChangePlanTests {
    let config = ConfigDeclarations(kexts: [kext("A.kext"), kext("B.kext")])

    @Test("config.plist is replaced when it differs")
    func configFile() throws {
        #expect(try plan(folder: ["config.plist": "2"], efi: ["config.plist": "1"], .init()).action("config.plist") == .replace)
        #expect(try plan(folder: ["config.plist": "1"], efi: ["config.plist": "1"], .init()).action("config.plist") == .unchanged)
        #expect(try plan(folder: ["config.plist": "1"], efi: [:], .init()).action("config.plist") == .add)
    }

    @Test("Counts only what will be written")
    func counting() throws {
        let plan = try plan(
            folder: ["config.plist": "2", "Kexts/A.kext/x": "1"],
            efi: ["config.plist": "1", "Kexts/B.kext/x": "1", "Kexts/Old.kext/x": "1"],
            config
        )
        #expect(plan.changes.count == 4)
        #expect(plan.toWrite.map(\.action) == [.replace, .add, .remove])
        #expect(plan.state == .ready)
    }

    @Test("Without any difference there is nothing to write")
    func noChanges() throws {
        let files = ["config.plist": "1", "Kexts/A.kext/x": "1", "Kexts/B.kext/x": "1"]
        #expect(try plan(folder: files, efi: files, config).state == .noChanges)
    }

    @Test("One blocked item blocks everything")
    func blocked() throws {
        let plan = try plan(folder: ["Kexts/A.kext/x": "1"], efi: [:], config)
        #expect(plan.state == .blocked)
    }

    @Test("OpenCore itself, Tools and Resources are never touched")
    func untouched() throws {
        let plan = try plan(folder: ["OpenCore.efi": "2", "Tools/Shell.efi": "2", "Resources/x": "2"], efi: ["OpenCore.efi": "1"], .init(tools: [file("Shell.efi")]))
        #expect(plan.changes.isEmpty)
    }

    @Test("T10.2 OpenCore.efi is the first change, and only if it was chosen")
    func openCore() throws {
        let folder = try tree(["OpenCore.efi": "2", "config.plist": "2"]), efi = try tree(["OpenCore.efi": "1", "config.plist": "1"])
        let upgrade = ChangePlan(folder: folder, efi: efi, config: .init(), openCore: .useFolder(FileDigest("2")))
        #expect(upgrade.changes == [.init(path: EFIPath("OpenCore.efi"), action: .update), .init(path: EFIPath("config.plist"), action: .replace)])
        #expect(ChangePlan(folder: folder, efi: efi, config: .init(), openCore: .keep).changes.map(\.path) == [EFIPath("config.plist")])
    }

    @Test("T10.2 An upgrade is enough to write something")
    func onlyOpenCore() throws {
        let plan = try ChangePlan(folder: tree(["OpenCore.efi": "2", "config.plist": "1"]), efi: tree(["OpenCore.efi": "1", "config.plist": "1"]), config: .init(), openCore: .useFolder(FileDigest("2")))
        #expect(plan.state == .ready)
        #expect(plan.toWrite.map(\.path) == [EFIPath("OpenCore.efi")])
    }
}

@Suite("T2.5 The edited image must be exactly what was planned")
struct MismatchTests {
    let folder = ["config.plist": "2", "Kexts/A.kext/x": "2"]
    let efi = ["OpenCore.efi": "9", "config.plist": "1", "Kexts/A.kext/x": "1", "Kexts/A.kext/old": "1", "Kexts/Gone.kext/x": "1"]
    let right = ["OpenCore.efi": "9", "config.plist": "2", "Kexts/A.kext/x": "2"]

    private func mismatches(_ result: [String: String]) throws -> [Problem] {
        let plan = try plan(folder: folder, efi: efi, ConfigDeclarations(kexts: [kext("A.kext")]))
        return try plan.mismatches(on: tree(result), folder: tree(folder), efi: tree(efi))
    }

    @Test("The planned result is accepted")
    func exact() throws {
        #expect(try mismatches(right).isEmpty)
    }

    @Test("Any difference is found", arguments: [
        ("config.plist", "1"), ("config.plist", nil), ("Kexts/A.kext/x", "7"), ("Kexts/A.kext/old", "1"),
        ("Kexts/Gone.kext/x", "1"), ("OpenCore.efi", nil), ("OpenCore.efi", "8"), ("New.efi", "1"),
    ])
    func different(path: String, digest: String?) throws {
        var result = right
        result[path] = digest
        #expect(try mismatches(result) == [.copyMismatch(EFIPath(path))])
    }

    @Test("T10.2 After an upgrade, OpenCore.efi must be the one of the folder", arguments: [("8", true), ("9", false), ("7", false), (nil, false)])
    func upgraded(digest: String?, isRight: Bool) throws {
        let folder = try tree(["OpenCore.efi": "8", "config.plist": "2"]), old = try tree(["OpenCore.efi": "9", "config.plist": "1"])
        let plan = ChangePlan(folder: folder, efi: old, config: .init(), openCore: .useFolder(FileDigest("8")))
        var result = ["config.plist": "2"]
        result["OpenCore.efi"] = digest
        #expect(try plan.mismatches(on: tree(result), folder: folder, efi: old) == (isRight ? [] : [.copyMismatch(EFIPath("OpenCore.efi"))]))
    }

    /// Happens only if the program is wrong: then it must not look like a finished upgrade.
    @Test("T10.2 An upgrade to a file that the folder does not have is never accepted", arguments: ["8", "9", nil])
    func lostFile(digest: String?) throws {
        let folder = try tree(["config.plist": "2"]), old = try tree(["OpenCore.efi": "9", "config.plist": "1"])
        let plan = ChangePlan(folder: folder, efi: old, config: .init(), openCore: .useFolder(FileDigest("8")))
        var result = ["config.plist": "2"]
        result["OpenCore.efi"] = digest
        #expect(try plan.mismatches(on: tree(result), folder: folder, efi: old) == [.copyMismatch(EFIPath("OpenCore.efi"))])
    }
}
