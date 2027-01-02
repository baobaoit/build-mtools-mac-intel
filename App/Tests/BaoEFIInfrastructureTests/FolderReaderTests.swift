import BaoEFIApplication
import BaoEFIDomain
import BaoEFIInfrastructure
import Foundation
import Testing

/// A config.plist with only the parts the app reads.
func configPlist(kexts: [String] = [], acpi: [String] = [], drivers: [String] = [], tools: [String] = [], vault: String = "Optional") -> String {
    func list(_ entries: [String]) -> String { "<array>\(entries.joined())</array>" }
    return """
        <?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict>
        <key>ACPI</key><dict><key>Add</key>\(list(acpi))</dict>
        <key>Kernel</key><dict><key>Add</key>\(list(kexts))</dict>
        <key>Misc</key><dict><key>Security</key><dict><key>Vault</key><string>\(vault)</string></dict><key>Tools</key>\(list(tools))</dict>
        <key>UEFI</key><dict><key>Drivers</key>\(list(drivers))</dict>
        </dict></plist>
        """
}

func entry(_ path: String, enabled: Bool = true) -> String {
    "<dict><key>Path</key><string>\(path)</string><key>Enabled</key><\(enabled)/></dict>"
}

func kextEntry(_ bundle: String, executable: String = "", enabled: Bool = true) -> String {
    "<dict><key>BundlePath</key><string>\(bundle)</string><key>ExecutablePath</key><string>\(executable)</string><key>PlistPath</key><string>Contents/Info.plist</string><key>Enabled</key><\(enabled)/></dict>"
}

@Suite("T3.5 Reading the prepared folder", .enabled(if: StandIns.isSupported))
struct FolderReaderTests {
    let mac: StandIns
    init() throws { mac = try StandIns() }

    private func read() async throws -> PreparedFolder { try await FolderReader().read(mac.source) }
    private func failure() async -> UnreadableFolder.Reason? {
        do { _ = try await FolderReader().read(mac.source); return nil } catch { return error.reason }
    }

    @Test("Reads the files and what config.plist declares")
    func reads() async throws {
        try mac.putInSource([
            "config.plist": configPlist(
                kexts: [kextEntry("Lilu.kext", executable: "Contents/MacOS/Lilu"), kextEntry("A.kext/Contents/PlugIns/B.kext", enabled: false)],
                acpi: [entry("SSDT-1.aml")], drivers: [entry("OpenRuntime.efi")], tools: [entry("Shell.efi", enabled: false)], vault: "Secure"
            ),
            "Kexts/Lilu.kext/Contents/Info.plist": "info", "ACPI/SSDT-1.aml": "x",
        ])
        let prepared = try await read()
        #expect(prepared.files.paths == [EFIPath("config.plist"), EFIPath("Kexts/Lilu.kext/Contents/Info.plist"), EFIPath("ACPI/SSDT-1.aml")])
        #expect(prepared.files[EFIPath("ACPI/SSDT-1.aml")]?.description == "2d711642b726b04401627ca9fbac32f5c8530fb1903cc4db02258717921a4881")
        #expect(prepared.config == ConfigDeclarations(
            kexts: [
                .init(bundle: EFIPath("Lilu.kext"), executable: EFIPath("Contents/MacOS/Lilu"), infoPlist: EFIPath("Contents/Info.plist"), isEnabled: true),
                .init(bundle: EFIPath("A.kext/Contents/PlugIns/B.kext"), executable: nil, infoPlist: EFIPath("Contents/Info.plist"), isEnabled: false),
            ],
            acpi: [.init(path: EFIPath("SSDT-1.aml"), isEnabled: true)], drivers: [.init(path: EFIPath("OpenRuntime.efi"), isEnabled: true, lacksHideVerbose: true)],
            tools: [.init(path: EFIPath("Shell.efi"), isEnabled: false)], usesVault: true
        ))
    }

    @Test("Names the drivers without HideVerbose, and never tools or ACPI files")
    func hideVerbose() async throws {
        let complete = entry("HfsPlus.efi").replacing("</dict>", with: "<key>HideVerbose</key><false/></dict>")
        try mac.putInSource(["config.plist": configPlist(
            acpi: [entry("A.aml")], drivers: [entry("OpenRuntime.efi"), complete, "<string>Old.efi</string>", entry("Off.efi", enabled: false)], tools: [entry("Shell.efi")]
        )])
        let config = try await read().config
        #expect(config.drivers.filter(\.lacksHideVerbose).map(\.path) == [EFIPath("OpenRuntime.efi"), EFIPath("Off.efi")])
        #expect((config.acpi + config.tools).filter(\.lacksHideVerbose).isEmpty)
    }

    @Test("Before OpenCore 0.7.3, drivers were plain texts and # turned them off")
    func oldDrivers() async throws {
        try mac.putInSource(["config.plist": configPlist(drivers: ["<string>OpenRuntime.efi</string>", "<string>#HfsPlus.efi</string>"])])
        #expect(try await read().config.drivers == [.init(path: EFIPath("OpenRuntime.efi"), isEnabled: true), .init(path: EFIPath("HfsPlus.efi"), isEnabled: false)])
    }

    @Test("Reads the version of each outermost kext, if it has one")
    func versions() async throws {
        func info(_ key: String, _ version: String) -> String { "<?xml version=\"1.0\"?><plist version=\"1.0\"><dict><key>\(key)</key><string>\(version)</string></dict></plist>" }
        try mac.putInSource([
            "config.plist": configPlist(), "Kexts/A.kext/Contents/Info.plist": info("CFBundleShortVersionString", "1.7.1"),
            "Kexts/A.kext/Contents/PlugIns/P.kext/Contents/Info.plist": info("CFBundleShortVersionString", "9"),
            "Kexts/B.kext/Contents/Info.plist": info("CFBundleVersion", "2.0"), "Kexts/C.kext/Contents/Info.plist": "broken",
        ])
        #expect(try await read().kextVersions == [EFIPath("Kexts/A.kext"): "1.7.1", EFIPath("Kexts/B.kext"): "2.0"])

        try mac.sh("mcopy -s -Q -i \"$DEVICE\" 'My OC/Kexts' ::/EFI/ 2>/dev/null; mmd -i \"$DEVICE\" ::/EFI/OC; mcopy -s -Q -i \"$DEVICE\" 'My OC/Kexts' ::/EFI/OC/")
        #expect(try await mac.images.kextVersions(in: .original(try await mac.backup())) == [EFIPath("Kexts/A.kext"): "1.7.1", EFIPath("Kexts/B.kext"): "2.0"])
    }

    @Test("Hidden files and everything outside config.plist, ACPI, Drivers and Kexts are left out")
    func leftOut() async throws {
        try mac.putInSource([
            "config.plist": configPlist(), ".DS_Store": "x", "Kexts/._Lilu.kext": "x", "Kexts/Lilu.kext/Contents/.DS_Store": "x",
            "Tools/Shell.efi": "x", "Notes.txt": "x", "OpenCore.efi": "x",
        ])
        #expect(try await read().files.paths == [EFIPath("config.plist")])
    }

    @Test("Unusual names", arguments: ["Tiếng Việt.kext", "New [1] *.kext", "It's.kext"])
    func names(name: String) async throws {
        try mac.putInSource(["config.plist": configPlist()])
        let folder = URL(filePath: mac.source.path).appending(path: "Kexts/\(name)/Contents")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: folder.appending(path: "Info.plist"))
        #expect(try await read().files[EFIPath("Kexts/\(name)/Contents/Info.plist")] != nil)
    }

    @Test("Without config.plist it is the wrong folder")
    func noConfig() async throws {
        try mac.putInSource(["Kexts/Lilu.kext/Contents/Info.plist": "x"])
        #expect(await failure() == .noConfigPlist)
        try mac.sh("rm -r 'My OC'")
        #expect(await failure() == .noConfigPlist)
    }

    @Test("A config.plist that cannot be understood is never read as an empty one", arguments: [
        "broken", "<?xml version=\"1.0\"?><plist version=\"1.0\"><array/></plist>", "<?xml version=\"1.0\"?><plist version=\"1.0\"><dict/></plist>",
    ])
    func brokenConfig(text: String) async throws {
        try mac.putInSource(["config.plist": text])
        #expect(await failure() == .problem(.damagedFile(EFIPath("config.plist"))))
    }

    @Test("One missing or wrong part is enough", arguments: [
        ("<key>Add</key><array></array></dict>\n<key>Misc", "</dict>\n<key>Misc"),   // no Kernel > Add
        ("<key>Kernel</key>", "<key>Kernal</key>"), ("<key>ACPI</key>", "<key>ACP</key>"), ("<key>UEFI</key>", "<key>UEF</key>"),
        ("<key>Tools</key>", "<key>Tool</key>"), ("<key>Drivers</key><array></array>", "<key>Drivers</key><string>x</string>"),
        ("<key>Drivers</key><array></array>", "<key>Drivers</key><array><dict/></array>"),
    ])
    func missingPart(part: String, change: String) async throws {
        let config = configPlist()
        try #require(config.contains(part))
        try mac.putInSource(["config.plist": config.replacing(part, with: change)])
        #expect(await failure() == .problem(.damagedFile(EFIPath("config.plist"))))
    }

    @Test("An empty config.plist is named as empty")
    func emptyConfig() async throws {
        try mac.putInSource(["config.plist": ""])
        #expect(await failure() == .problem(.emptyFile(EFIPath("config.plist"))))
    }

    @Test("Names that clash on FAT, and links, which FAT does not have")
    func unsupported() async throws {
        try mac.putInSource(["config.plist": configPlist(), "ACPI/a.aml": "1", "ACPI/A.aml": "2"])
        #expect(await failure() == .problem(.nameClash(EFIPath("ACPI/a.aml"))))
        try mac.sh("cd 'My OC/ACPI'; rm A.aml; ln -s a.aml b.aml")
        #expect(await failure() == .problem(.damagedFile(EFIPath("ACPI/b.aml"))))
    }

    @Test("Nothing in the folder is changed")
    func readOnly() async throws {
        try mac.putInSource(["config.plist": configPlist(), "ACPI/a.aml": "1", ".DS_Store": "x"])
        let before = try mac.sh("ls -laR --time-style=full-iso 'My OC'")
        _ = try await read()
        #expect(try mac.sh("ls -laR --time-style=full-iso 'My OC'") == before)
    }
}
