import BaoEFIApplication
import BaoEFIDomain
@testable import BaoEFIInfrastructure
import Foundation
import Testing
#if os(Linux)
import Glibc

/// Changes who the thread is when it opens files. Glibc has it, but does not export it to Swift.
@_silgen_name("setfsuid") @discardableResult private func setfsuid(_ user: UInt32) -> Int32
#endif

@Suite("T10.9 What an upgrade needs from the prepared folder", .enabled(if: StandIns.isSupported))
struct UpgradeFilesTests {
    let mac: StandIns
    private let openCore = EFIPath("OpenCore.efi")

    init() throws {
        mac = try StandIns()
        try mac.putInSource(["config.plist": configPlist(), "Kexts/A.kext/Contents/Info.plist": "a"])
    }

    private func put(_ data: Data, at path: String) throws {
        let file = URL(filePath: mac.source.path).appending(path: path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: file)
    }

    /// Whatever is wrong with the files of an upgrade, all other files are there, and only they.
    private func read() async throws -> PreparedFolder {
        let prepared = try await FolderReader().read(mac.source)
        #expect(prepared.files.paths == [EFIPath("config.plist"), EFIPath("Kexts/A.kext/Contents/Info.plist")])
        return prepared
    }

    private func digest(_ path: String) throws -> FileDigest { FileDigest(try mac.sh("sha256sum 'My OC/\(path)'").prefix(64).description) }

    @Test("Without OpenCore.efi there is nothing to upgrade")
    func none() async throws {
        try mac.putInSource(["Resources/Font/Font_1x.png": "1"])
        try mac.sh("ln -s x 'My OC/Resources/Font/link'")
        let prepared = try await read()
        #expect(prepared.openCore == .none)
        #expect(prepared.upgradeFiles.isEmpty)
        #expect(prepared.resourcesProblem == nil)
    }

    @Test("OpenCore.efi and what the boot menu uses, apart from the other files", arguments: ["OpenCore.efi", "opencore.EFI"])
    func usable(name: String) async throws {
        try put(FileSamples.efi, at: name)
        let used = ["Font/Font_1x.png", "Image/Acidanthera/GoldenGate/CapsLock.icns", "Label/Apple.lbl"]
        for path in used + ["Audio/a.mp3", "Image/.DS_Store", "Image/Acidanthera/GoldenGate/._CapsLock.icns", "Other/x"] { try put(Data(path.utf8), at: "Resources/\(path)") }
        let prepared = try await read()
        #expect(prepared.openCore == .file(try digest(name)))
        #expect(Set(prepared.upgradeFiles.keys) == Set([openCore] + used.map { EFIPath("Resources/\($0)") }))
        #expect(prepared.upgradeFiles[openCore] == (try digest(name)))
        for path in used { #expect(prepared.upgradeFiles[EFIPath("Resources/\(path)")] == (try digest("Resources/\(path)"))) }
        #expect(prepared.resourcesProblem == nil)
    }

    @Test("An OpenCore.efi that cannot be used", arguments: [
        (": > OpenCore.efi", UnusableFile.Reason.empty), ("truncate -s -10 OpenCore.efi", .damaged), ("echo x > OpenCore.efi", .damaged),
        ("mv OpenCore.efi other; ln -s other OpenCore.efi", .link), ("rm OpenCore.efi; ln -s nothing OpenCore.efi", .link),
        ("rm OpenCore.efi; mkdir OpenCore.efi", .damaged), ("cp OpenCore.efi opencore.efi", .nameClash),
    ])
    func unusable(change: String, reason: UnusableFile.Reason) async throws {
        try put(FileSamples.efi, at: "OpenCore.efi")
        try mac.sh("cd 'My OC'; \(change)")
        let prepared = try await read()
        #expect(prepared.openCore == .unusable(reason))
        #expect(prepared.upgradeFiles.isEmpty)
    }

    @Test("A file in Resources that cannot be used is named, and the other parts are still read", arguments: [
        ("ln -s a Image/Set/b.icns", "Image/Set/b.icns", UnusableFile.Reason.link), ("echo 2 > Image/Set/A.icns", "Image/Set/a.icns", .nameClash),
        ("mv Image other; ln -s other Image", "Image", .link), ("mkdir IMAGE; cp -r Image/Set IMAGE", "Image/Set/a.icns", .nameClash),
    ])
    func resources(change: String, path: String, reason: UnusableFile.Reason) async throws {
        try put(FileSamples.efi, at: "OpenCore.efi")
        try mac.putInSource(["Resources/Image/Set/a.icns": "1", "Resources/Font/f.png": "1", "Resources/Label/l.lbl": "1"])
        try mac.sh("cd 'My OC/Resources'; \(change)")
        let prepared = try await read()
        #expect(prepared.openCore == .file(try digest("OpenCore.efi")))
        #expect(prepared.resourcesProblem == UnusableFile(EFIPath("Resources/\(path)"), reason))
        #expect(Set(prepared.upgradeFiles.keys) == [openCore, EFIPath("Resources/Font/f.png"), EFIPath("Resources/Label/l.lbl")])
    }

    @Test("Resources itself may be a link or exist twice", arguments: [("mv Resources other; ln -s other Resources", UnusableFile.Reason.link), ("mkdir resources", .nameClash)])
    func resourcesFolder(change: String, reason: UnusableFile.Reason) async throws {
        try put(FileSamples.efi, at: "OpenCore.efi")
        try mac.putInSource(["Resources/Font/f.png": "1"])
        try mac.sh("cd 'My OC'; \(change)")
        let prepared = try await read()
        #expect(prepared.resourcesProblem == UnusableFile(EFIPath("Resources"), reason))
        #expect(Set(prepared.upgradeFiles.keys) == [openCore])
    }

    @Test("What the app does not read there does not matter")
    func audio() async throws {
        try put(FileSamples.efi, at: "OpenCore.efi")
        try mac.sh("mkdir -p 'My OC/Resources/Audio'; ln -s x 'My OC/Resources/Audio/link'; ln -s x 'My OC/Resources/link'")
        #expect(try await read().resourcesProblem == nil)
    }

    #if os(Linux)
    /// The tests run as root, who may read everything. So another user looks at the files, in a thread of its own.
    private func asNobody<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { continuation in
            Thread { setfsuid(65534); continuation.resume(returning: work()); setfsuid(0) }.start()
        }
    }

    @Test("Files that may not be read", .enabled(if: geteuid() == 0))
    func noPermission() async throws {
        try put(FileSamples.efi, at: "OpenCore.efi")
        try mac.putInSource(["Resources/Image/a.icns": "1", "Resources/Font/f.png": "1"])
        let folder = URL(filePath: mac.source.path)
        try mac.sh("chmod -R a+rX . ; chmod 600 'My OC/Resources/Image/a.icns'")
        #expect(await asNobody { UpgradeFiles(in: folder).resourcesProblem } == UnusableFile(EFIPath("Resources/Image/a.icns"), .unreadable))
        try mac.sh("chmod 700 'My OC/Resources/Image'")
        #expect(await asNobody { UpgradeFiles(in: folder).resourcesProblem } == UnusableFile(EFIPath("Resources/Image"), .unreadable))
        try mac.sh("chmod 600 'My OC/OpenCore.efi'")
        #expect(await (asNobody { UpgradeFiles(in: folder) }).digests().openCore == .unusable(.unreadable))
    }
    #endif

    @Test("How OpenCore shows its boot menu")
    func picker() async throws {
        #expect(try await read().config.picker == .init())
        let config = configPlist()
            .replacing("<key>Misc</key><dict>", with: "<key>Misc</key><dict><key>Boot</key><dict><key>PickerMode</key><string>\n\tExternal </string><key>PickerVariant</key><string>Acidanthera\\Syrah</string><key>PickerAttributes</key><integer>17</integer></dict>")
            .replacing("<key>UEFI</key><dict>", with: "<key>UEFI</key><dict><key>Output</key><dict><key>UIScale</key><integer>-1</integer></dict>")
        try mac.putInSource(["config.plist": config])
        #expect(try await read().config.picker == .init(mode: "External", variant: #"Acidanthera\Syrah"#, attributes: 17, uiScale: -1))
        try mac.putInSource(["config.plist": config.replacing("<integer>17</integer>", with: "<string>x</string>").replacing("PickerMode", with: "Other")])
        #expect(try await read().config.picker == .init(variant: #"Acidanthera\Syrah"#, uiScale: -1))
    }

    @Test("Nothing in the folder is changed")
    func readOnly() async throws {
        try put(FileSamples.efi, at: "OpenCore.efi")
        try mac.putInSource(["Resources/Font/f.png": "1", "Resources/Image/.DS_Store": "1"])
        let before = try mac.sh("ls -laR --time-style=full-iso 'My OC'")
        _ = try await read()
        #expect(try mac.sh("ls -laR --time-style=full-iso 'My OC'") == before)
    }
}
