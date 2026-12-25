import BaoEFIApplication
import BaoEFIDomain
import BaoEFIInfrastructure
import Foundation
import Testing

// Every serial number here is made up, or one of the samples that OpenCore comes with.

/// The parts of a config.plist that belong to the drive, with some traps around them.
private func config(
    target: String = "<integer>65</integer>", applePanic: String = "<true/>", mlb: String = "<string>M0000000000000001</string>", rom: String = "<data>ESIzRFVm</data>",
    serial: String = "<string>W00000000001</string>", uuid: String = "<string>00000000-0000-0000-0000-000000000000</string>",
    model: String = "<key>SystemProductName</key><string>MacBookPro16,2</string>", automatic: String = "<key>Automatic</key>\n\t\t<true/>", timeout: Int = 5
) -> String {
    """
    <?xml version="1.0" encoding="UTF-8"?>
    <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
    <!-- <key>Misc</key><dict><key>Debug</key><dict><key>Target</key><integer>1</integer></dict></dict> -->
    <plist version="1.0">
    <dict>
    \t<key>#WARNING - 1 &amp; 2</key>
    \t<string><![CDATA[ <key>Target</key><integer>2</integer> ]]> &amp; Tiếng Việt</string>
    \t<key>Kernel</key>
    \t<dict>
    \t\t<key>Add</key>
    \t\t<array><dict><key>Target</key><integer>7</integer><key>Empty</key><string/></dict><array/></array>
    \t\t<key>Target</key><integer>8</integer>
    \t</dict>
    \t<key>Misc</key>
    \t<dict>
    \t\t<key>Boot</key><dict><key>Timeout</key><integer>\(timeout)</integer></dict>
    \t\t<key>Debug</key>
    \t\t<dict>
    \t\t\t<key>AppleDebug</key>
    \t\t\t<true/>
    \t\t\t<key>ApplePanic</key>
    \t\t\t\(applePanic)
    \t\t\t<key>Target</key><!-- 65 = file -->
    \t\t\t\(target)
    \t\t</dict>
    \t</dict>
    \t<key>PlatformInfo</key>
    \t<dict>
    \t\t\(automatic)
    \t\t<key>Generic</key>
    \t\t<dict>
    \t\t\t<key>MLB</key>\(mlb)
    \t\t\t<key>ROM</key>
    \t\t\t\(rom)
    \t\t\t\(model)
    \t\t\t<key>SystemSerialNumber</key>
    \t\t\t\(serial)
    \t\t\t<key>SystemUUID</key>\(uuid)
    \t\t</dict>
    \t</dict>
    </dict>
    </plist>

    """
}

private let sample = SerialNumbers(mlb: "M0000000000000001", rom: [0x11, 0x22, 0x33, 0x44, 0x55, 0x66], serialNumber: "W00000000001", uuid: "00000000-0000-0000-0000-000000000000")
private let mine = SerialNumbers(mlb: "C02TESTTESTTEST01", rom: [0, 1, 2, 3, 4, 5], serialNumber: "C02TESTTEST1", uuid: "11111111-2222-4333-8444-555555555555")
/// The same file on an SSD.
private func onSSD(target: String = "<integer>3</integer>", rom: String = "<data>\n\t\t\tAAECAwQF\n\t\t\t</data>") -> String {
    config(target: target, mlb: "<string>C02TESTTESTTEST01</string>", rom: rom, serial: "<string>C02TESTTEST1</string>", uuid: "<string>11111111-2222-4333-8444-555555555555</string>")
}

@Suite("T6.4 The settings of the drive in the text of config.plist")
struct ConfigPlistTests {
    private let editor = ConfigPlistEditor()
    private let kept: [DriveKey] = [.target, .mlb, .rom, .serialNumber, .uuid]

    private func file(_ text: String) -> ConfigFile { ConfigFile(bytes: Array(text.utf8), digest: FileDigest("not used")) }
    private func values(_ text: String) async -> DriveValues { await editor.values(in: file(text)) }
    private func replacing(_ values: [DriveKey: NewConfigValue], in text: String) async throws -> String {
        String(decoding: try await editor.replacing(values, in: file(text)).bytes, as: UTF8.self)
    }
    private func keeping(_ keys: [DriveKey], of old: String, in new: String) async throws -> String {
        try await replacing(Dictionary(uniqueKeysWithValues: keys.map { ($0, .copied(from: file(old))) }), in: new)
    }

    @Test("Reads the settings, and is not misled by comments, texts and other sections")
    func reads() async {
        #expect(await values(config()) == DriveValues(target: 65, applePanic: true, serials: sample, model: "MacBookPro16,2", isAutomatic: true))
        #expect(await values(onSSD()) == DriveValues(target: 3, applePanic: true, serials: mine, model: "MacBookPro16,2", isAutomatic: true))
        #expect(await values(config(target: "<integer>0x43</integer>", applePanic: "<false/>")).target == 67)
        #expect(await values(config(applePanic: "<false/>")).applePanic == false)
        #expect(await values(config(applePanic: "<false></false>")).applePanic == false)
    }

    @Test("Automatic that is off or missing (AT-10)", arguments: ["<key>Automatic</key><false/>", "<!-- no Automatic -->"])
    func automatic(text: String) async {
        #expect(await values(config(automatic: text)) == DriveValues(target: 65, applePanic: true, serials: sample, model: "MacBookPro16,2", isAutomatic: false))
    }

    @Test("OEM instead of a ROM, and empty values (AT-09)")
    func empty() async {
        let oem = await values(config(mlb: "<string/>", rom: "<string>OEM</string>", serial: "<string></string>", uuid: "<string>OEM</string>"))
        #expect(oem.unclearKeys.isEmpty)
        #expect(oem.serials?.emptyKeys == [.mlb, .rom, .serialNumber])
        #expect(await values(config(rom: "<data></data>")).serials?.emptyKeys == [.rom])
        #expect(await values(config(rom: "<data>T0VN</data>")).serials?.emptyKeys == [.rom])
        #expect(await values(config(rom: "<string/>")).serials?.emptyKeys == [.rom])
    }

    /// A ROM has 6 bytes, and a string needs one more for its end. ocvalidate has nothing against it.
    @Test("Another string is no ROM, because OpenCore ignores it (AT-41)", arguments: ["112233AABBCC", "ESIzRFVm", "oem", "12345"])
    func romAsString(text: String) async {
        let values = await values(config(rom: "<string>\(text)</string>"))
        #expect(values.serials == nil)
        #expect(values.unclearKeys == [.rom])
    }

    @Test("Spaces and line breaks around a text do not count, because OpenCore ignores them (AT-41)", arguments: [" ", "\n\t\t\t", "\r\n"])
    func spaces(space: String) async {
        func text(_ text: String) -> String { "<string>\(space)\(text)\(space)</string>" }
        let spaced = config(mlb: text("M0000000000000001"), serial: text("W00000000001"), uuid: text("00000000-0000-0000-0000-000000000000"), model: "<key>SystemProductName</key>\(text("MacBookPro16,2"))")
        #expect(await values(spaced) == DriveValues(target: 65, applePanic: true, serials: sample, model: "MacBookPro16,2", isAutomatic: true))
        #expect(await values(config(mlb: text("OEM"), rom: text("OEM"), serial: text(""))).serials?.emptyKeys == [.mlb, .rom, .serialNumber])
        #expect(await values(config(serial: text("C02 TEST"))).serials == SerialNumbers(mlb: "M0000000000000001", rom: [0x11, 0x22, 0x33, 0x44, 0x55, 0x66], serialNumber: "C02 TEST", uuid: "00000000-0000-0000-0000-000000000000"))
    }

    @Test("A setting that is missing, doubled or of the wrong kind is named, and never guessed (AT-32)", arguments: [
        ("<key>Target</key><!-- 65 = file -->\n\t\t\t<integer>65</integer>", "", [DriveKey.target]),
        ("<key>ApplePanic</key>", "<key>ApplePanik</key>", [.applePanic]),
        ("<key>AppleDebug</key>\n\t\t\t<true/>", "<key>Target</key><integer>3</integer>", [.target]),
        ("<integer>65</integer>", "<string>65</string>", [.target]), ("<integer>65</integer>", "<true/>", [.target]),
        ("<key>MLB</key>", "<key>MLB</key><string>a</string><key>MLB</key>", [.mlb]),
        ("<string>MacBookPro16,2</string>", "<string/>", [.model]),
        ("<key>SystemProductName</key><string>MacBookPro16,2</string>", "", [.model]),
        ("<key>Automatic</key>\n\t\t<true/>", "<key>Automatic</key><true/><key>Automatic</key><false/>", [.automatic]),
        ("<key>Automatic</key>\n\t\t<true/>", "<key>Automatic</key><string>yes</string>", [.automatic]),
        ("<key>Debug</key>", "<key>Debug</key><dict/><key>Debug</key>", [.target, .applePanic]),
        // OpenCore ignores spaces around a key, so these are doubled, too. ocvalidate says nothing about them.
        ("<key>AppleDebug</key>\n\t\t\t<true/>", "<key>Target </key><integer>65</integer>", [.target]),
        ("<key>AppleDebug</key>\n\t\t\t<true/>", "<key>\n\tTarget</key><integer>65</integer>", [.target]),
        ("<key>Debug</key>", "<key> Debug</key><dict/><key>Debug</key>", [.target, .applePanic]),
        ("<key>MLB</key>", "<key>MLB </key>", [.mlb]),
        ("<key>Boot</key>", "<key>Debug</key><dict><key>Target</key><integer>3</integer></dict><key>Boot</key>", [.target, .applePanic]),
        ("<key>PlatformInfo</key>", "<key>Platform</key>", [.mlb, .rom, .serialNumber, .uuid, .model]),
        // OpenCore and Foundation read `&#97;` differently.
        ("<key>Target</key><!--", "<key>T&#97;rget</key><!--", DriveKey.allCases),
        ("<key>AppleDebug</key>\n\t\t\t<true/>", "<key>T&#97;rget</key><integer>3</integer>", DriveKey.allCases),
        ("<integer>65</integer>", "<integer>65</integer><key>T&#97;rget</key><integer>3</integer>", DriveKey.allCases),
        ("<string>W00000000001</string>", "<string>W0000000000&#49;</string>", [.serialNumber]),
    ])
    func unclear(part: String, change: String, keys: [DriveKey]) async throws {
        let text = config()
        try #require(text.contains(part), "\(part)")
        let changed = text.replacing(part, with: change)
        let values = await values(changed)
        #expect(values.unclearKeys == keys)
        if keys.contains(.target) { #expect(values.target == nil) }
        if keys.contains(.serialNumber) { #expect(values.serials == nil) }
        for key in keys where key.setting != nil {
            await #expect(throws: (any Error).self) { try await replacing([key: .copied(from: file(onSSD()))], in: changed) }
            await #expect(throws: (any Error).self) { try await replacing([key: .copied(from: file(changed))], in: onSSD()) }
        }
    }

    @Test("Something that is no XML property list has no readable settings", arguments: ["", "broken", "<plist", "<?xml version=\"1.0\"?><plist version=\"1.0\"><array/></plist>"])
    func noConfig(text: String) async {
        #expect(await values(text).target == nil)
        #expect(await values(text).serials == nil)
        #expect(await !values(text).unclearKeys.isEmpty)
        await #expect(throws: (any Error).self) { try await replacing([.target: .number(3)], in: text) }
    }

    @Test("A binary property list is not edited, although it can be read")
    func binary() async throws {
        let list = try PropertyListSerialization.propertyList(from: Data(config().utf8), format: nil)
        let bytes = try PropertyListSerialization.data(fromPropertyList: list, format: .binary, options: 0)
        let binary = ConfigFile(bytes: Array(bytes), digest: FileDigest("1"))
        #expect(await editor.values(in: binary) == .unreadable)
        await #expect(throws: (any Error).self) { try await editor.replacing([.target: .number(3)], in: binary) }
        #expect(await editor.isSame(binary, as: binary))
        #expect(await !editor.isSame(binary, as: file(config())))
    }

    @Test("Only the values change. Comments, order, spaces and line ends stay as they are (AT-04)", arguments: [false, true])
    func replaces(hasWindowsLineEnds: Bool) async throws {
        func text(_ text: String) -> String { hasWindowsLineEnds ? text.replacing("\n", with: "\r\n") : text }
        let folder = text(config(timeout: 9))
        let result = try await keeping(kept, of: text(onSSD()), in: folder)
        let expected = text(config(
            target: "<integer>3</integer>", mlb: "<string>C02TESTTESTTEST01</string>", rom: "<data>\n\t\t\tAAECAwQF\n\t\t\t</data>", serial: "<string>C02TESTTEST1</string>",
            uuid: "<string>11111111-2222-4333-8444-555555555555</string>", timeout: 9
        ))
        #expect(result == expected)
        #expect(try await replacing([.target: .number(3)], in: folder) == text(config(target: "<integer>3</integer>", timeout: 9)))
    }

    @Test("If only settings of the drive differ, the result is the file on the EFI, byte by byte (AT-03)")
    func identical() async throws {
        #expect(try await keeping(kept, of: onSSD(), in: config()) == onSSD())
    }

    @Test("A digest of the new contents comes with them")
    func digest() async throws {
        let result = try await editor.replacing([.target: .number(3)], in: file(config()))
        let saved = FileManager.default.temporaryDirectory.appending(path: "BaoEFI-digest-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: saved) }
        try Data(result.bytes).write(to: saved)
        #expect(try StandIns.shell("shasum -a 256 '\(saved.path)'").prefix(64) == result.digest.description)
    }

    @Test("Tells whether anything but the settings of the drive differs (AT-38)")
    func same() async {
        #expect(await editor.isSame(file(config()), as: file(onSSD())))
        #expect(await !editor.isSame(file(config()), as: file(config(timeout: 9))))
        #expect(await !editor.isSame(file(config()), as: file(config(model: "<key>SystemProductName</key><string>MacBookPro16,4</string>"))))
        #expect(await !editor.isSame(file(config()), as: file(config(automatic: "<key>Automatic</key><false/>"))))
        #expect(await !editor.isSame(file(config()), as: file(config().replacing("65 = file", with: "65 = log"))))
        #expect(await !editor.isSame(file(config()), as: file(config().replacing("\n", with: "\r\n"))))
        #expect(await !editor.isSame(file(config()), as: file("broken")))
        // Two settings that have changed places.
        let swapped = config().replacing("<key>AppleDebug</key>\n\t\t\t<true/>\n\t\t\t<key>ApplePanic</key>", with: "<key>ApplePanic</key>\n\t\t\t<true/>\n\t\t\t<key>AppleDebug</key>")
        #expect(await !editor.isSame(file(config()), as: file(swapped)))
    }
}

@Suite("T6.4 config.plist in a folder and on an image", .enabled(if: StandIns.isSupported))
struct ConfigFileOnImageTests {
    let mac: StandIns
    init() throws { mac = try StandIns() }

    private func file(_ text: String) -> ConfigFile { ConfigFile(bytes: Array(text.utf8), digest: FileDigest("not used")) }
    private func change(_ path: String, _ action: ChangePlan.Action) -> ChangePlan.Change { .init(path: EFIPath(path), action: action) }

    @Test("The text, its digest and what it declares come from the same moment, even while it is being saved (AT-23)")
    func sameMoment() async throws {
        let versions = [["A.efi"], ["A.efi", "B.efi"]].map { names in (text: configPlist(drivers: names.map { entry($0) }), count: names.count) }
        let digests = try versions.map { FileDigest(try mac.sh("printf '%s' '\($0.text)' | sha256sum").prefix(64).description) }
        try mac.putInSource(["config.plist": versions[0].text])
        let target = URL(filePath: mac.source.path + "/config.plist")
        let saving = Task.detached {
            while !Task.isCancelled { for version in versions { try Data(version.text.utf8).write(to: target, options: .atomic) } }
        }
        defer { saving.cancel() }
        for _ in 1...8 {
            // While a file is being replaced, another one may be there for a moment.
            guard let folder = try? await FolderReader().read(mac.source) else { continue }
            let index = try #require(versions.firstIndex { $0.count == folder.config.drivers.count })
            #expect(folder.configFile.bytes == Array(versions[index].text.utf8))
            #expect(folder.configFile.digest == digests[index])
            #expect(folder.files[EFIPath("config.plist")] == digests[index])
        }
    }

    @Test("Reads config.plist from an image in any letter case")
    func onImage() async throws {
        #expect(try await mac.images.configFile(in: .original(try await mac.backup())) == nil)
        try mac.putOnEFI(["CONFIG.plist": "text", "a": "b"])
        let config = try #require(try await mac.images.configFile(in: .original(try await mac.backup())))
        #expect(config.bytes == Array("text".utf8))
        #expect(FileDigest(try mac.sh("printf text | sha256sum").prefix(64).description) == config.digest)
    }

    @Test("The adapted text goes to the EFI, not the file in the folder, which stays as it is (AT-05)")
    func apply() async throws {
        try mac.putOnEFI(["config.plist": "old", "ACPI/1.aml": "1"])
        try mac.putInSource(["Config.plist": "folder", "ACPI/2.aml": "2"])
        try mac.sh("touch -d '2026-01-02 03:04:06' 'My OC/Config.plist'")
        func source() throws -> String { try mac.sh("find 'My OC' -printf '%p %m %s %t\\n' | sort; cat 'My OC/Config.plist'") }
        let before = try source()
        let backup = try await mac.backup()
        try await mac.images.makeWorkingCopy(of: backup)
        try await mac.images.apply([change("config.plist", .replace), change("ACPI/2.aml", .add)], from: mac.source, config: file("adapted"), toWorkingCopyOf: backup)
        #expect(try mac.list(.workingCopy(backup)) == ["EFI/OC/ACPI/1.aml=1", "EFI/OC/ACPI/2.aml=2", "EFI/OC/Config.plist=adapted"])
        #expect(try source() == before)
        #expect(try mac.sh("mdir -i '\(mac.folders.image(.workingCopy(backup)).path)' ::/EFI/OC").contains("2026-01-02"), "the date is the one of the person's file")
    }

    @Test("An unchanged config.plist is not touched")
    func unchanged() async throws {
        try mac.putOnEFI(["config.plist": "old"])
        try mac.putInSource(["config.plist": "folder", "ACPI/2.aml": "2"])
        let backup = try await mac.backup()
        try await mac.images.makeWorkingCopy(of: backup)
        try await mac.images.apply([change("ACPI/2.aml", .add)], from: mac.source, config: file("adapted"), toWorkingCopyOf: backup)
        #expect(try mac.list(.workingCopy(backup)) == ["EFI/OC/ACPI/2.aml=2", "EFI/OC/config.plist=old"])
    }

    @Test("EFI/OC of a backup with another config.plist (AT-22)")
    func replaceOpenCore() async throws {
        try mac.putOnEFI(["Config.PLIST": "old", "a": "a"])
        let backup = try await mac.backup()
        try mac.sh("mdeltree -i \"$DEVICE\" ::/EFI/OC")
        try mac.putOnEFI(["config.plist": "new"])
        let current = try await mac.backup()
        try await mac.images.makeWorkingCopy(of: current)
        try await mac.images.replaceOpenCore(inWorkingCopyOf: current, with: backup, config: file("with 3"))
        #expect(try mac.list(.workingCopy(current)) == ["EFI/OC/Config.PLIST=with 3", "EFI/OC/a=a"])
        #expect(try await mac.images.configFile(in: .original(backup))?.bytes == Array("old".utf8), "the backup never changes")
    }
}
