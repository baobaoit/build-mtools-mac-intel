import BaoEFIApplication
import BaoEFIDomain
@testable import BaoEFITestSupport
import Testing

/// The table about empty files in docs/PLAN.md, section 4.
@Suite("Empty files: from the EFI and from the prepared folder")
struct EmptyFileMatrixTests {
    enum Result { case write, writeWithWarning, blocked }

    struct Row: Sendable, CustomTestStringConvertible {
        let place: String
        let onEFI: String?
        let inFolder: String?
        let declared: Bool
        let result: Result
        var testDescription: String { "\(place): EFI \(onEFI ?? "–"), folder \(inFolder ?? "–"), declared \(declared)" }
    }

    static let empty = FileDigest.emptyFile.description

    static let rows = ["ACPI", "Drivers"].flatMap { place in [
        Row(place: place, onEFI: empty, inFolder: nil, declared: false, result: .writeWithWarning),
        Row(place: place, onEFI: empty, inFolder: "good", declared: false, result: .writeWithWarning),
        Row(place: place, onEFI: empty, inFolder: "good", declared: true, result: .write),
        Row(place: place, onEFI: empty, inFolder: nil, declared: true, result: .blocked),
        Row(place: place, onEFI: "good", inFolder: empty, declared: true, result: .blocked),
        Row(place: place, onEFI: nil, inFolder: empty, declared: false, result: .write),
    ] } + [
        Row(place: "Tools", onEFI: empty, inFolder: nil, declared: false, result: .writeWithWarning),
        Row(place: "Tools", onEFI: empty, inFolder: "good", declared: true, result: .blocked),   // Tools are never copied
        Row(place: "Kexts", onEFI: empty, inFolder: nil, declared: false, result: .write),       // removed
        Row(place: "Kexts", onEFI: empty, inFolder: "good", declared: true, result: .write),     // replaced
        Row(place: "Kexts", onEFI: empty, inFolder: nil, declared: true, result: .blocked),
        Row(place: "Kexts", onEFI: "good", inFolder: empty, declared: true, result: .blocked),
        Row(place: "Kexts", onEFI: nil, inFolder: empty, declared: false, result: .blocked),
    ]

    @Test("Every row", arguments: rows)
    func matrix(row: Row) async throws {
        let mac = FakeMac()
        let isKext = row.place == "Kexts"
        let path = isKext ? "Kexts/X.kext/Contents/Info.plist" : "\(row.place)/X.efi"
        let files = row.declared && !isKext ? [ConfigDeclarations.File(path: EFIPath("X.efi"), isEnabled: true)] : []
        let kexts = row.declared && isKext ? [ConfigDeclarations.Kext(bundle: EFIPath("X.kext"), executable: nil, infoPlist: EFIPath("Contents/Info.plist"), isEnabled: true)] : []
        await mac.set {
            $0.efi = ["OpenCore.efi": "a8", "config.plist": "1"]
            $0.folderFiles = ["config.plist": "2"]
            $0.efi[path] = row.onEFI
            $0.folderFiles[path] = row.inFolder
            $0.config = ConfigDeclarations(kexts: kexts, acpi: row.place == "ACPI" ? files : [], drivers: row.place == "Drivers" ? files : [], tools: row.place == "Tools" ? files : [])
        }
        let (session, edit) = try await PrepareEdit(folders: mac, images: mac, configs: mac, releases: mac, validator: mac)(
            EditSession(partition: .ssd, backup: .sample()), folder: FolderPath("/f"), openCore: OpenCoreBuild(version: OpenCoreVersion("1.0.8")!, type: .release))
        let canWrite = (try? session.writeRequest(connected: PartitionList([.ssd]))) != nil
        let warns = try !edit.get().unusedBrokenFiles.isEmpty
        #expect(canWrite == (row.result != .blocked))
        #expect(warns == (row.result == .writeWithWarning))
    }
}
