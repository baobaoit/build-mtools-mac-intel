import BaoEFIApplication
import BaoEFIDomain
import BaoEFIInfrastructure
import Foundation

/// The real efi-safe with stand-ins for macOS commands (tests/standins.sh), in a folder of its own.
/// They need the FAT tools of Linux, so on a Mac only the tests with real disk images run.
final class StandIns: Sendable {
    static var isSupported: Bool {
        #if os(Linux)
        true
        #else
        false
        #endif
    }

    let folder: URL
    let folders: AppFolders
    let tools: Toolbox
    let partition = EFIPartition(id: PartitionID("U-1"), device: "disk9s1", driveName: "Test", connection: .usb, size: 8_388_608, isMounted: false)

    static let repository = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    init() throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "BaoEFI-tests-\(UUID().uuidString)")
        folders = AppFolders(root: folder.appending(path: "Application Support"))
        try Self.shell("bash '\(Self.repository.path)/tests/standins.sh' '\(folder.path)'")
        tools = Toolbox(efiSafe: folder.appending(path: "efi-safe").path, path: "\(folder.path)/bin:/usr/bin:/bin:/usr/sbin:/sbin", locks: folder.appending(path: "run"))
        try fake("osascript", """
            [ ! -e '\(folder.path)/cancel' ] || { echo 'execution error: User canceled. (-128)' >&2; exit 1; }
            while [ "$1" = -e ]; do shift 2; done; "$@"
            """)
        try fake("fsck_msdos", "exec fsck.fat -n \"$2\"")
        try sh("truncate -s 8M \"$DEVICE\"; mkfs.fat \"$DEVICE\" >/dev/null; mmd -i \"$DEVICE\" ::/EFI")
    }

    deinit { try? FileManager.default.removeItem(at: folder) }

    var device: EFISafeDevice { EFISafeDevice(tools: tools, folders: folders) }
    var store: FileBackupStore { FileBackupStore(folders: folders) }
    var images: MtoolsImageStore { MtoolsImageStore(tools: tools, folders: folders) }
    var source: FolderPath { FolderPath(folder.appending(path: "My OC").path) }

    func fake(_ command: String, _ script: String) throws {
        let text = folder.appending(path: "\(command).txt")
        try Data("#!/bin/bash\n\(script)\n".utf8).write(to: text)
        // A process that another test starts right now can keep a file open that this one is writing, and
        // such a file cannot be run. So the one to run is written by a process of its own.
        try sh("install -m 755 '\(command).txt' 'bin/\(command)'; rm '\(command).txt'")
    }

    /// Runs a script in the folder; `$DEVICE` is the partition.
    @discardableResult
    func sh(_ script: String) throws -> String {
        try Self.shell("cd '\(folder.path)'; export DEVICE='\(folder.path)/dev/rdisk9s1'; \(script)")
    }

    func put(_ text: String, at path: String) throws {
        try sh("mkdir -p \"$(dirname '\(path)')\"; printf '%s' '\(text)' > '\(path)'")
    }

    /// Puts files into the partition, given as in a folder with the layout of `EFI/OC`.
    func putOnEFI(_ files: [String: String]) throws {
        for (path, text) in files { try put(text, at: "new/EFI/OC/\(path)") }
        try sh("LC_ALL=C.UTF-8 mcopy -s -Q -i \"$DEVICE\" new/EFI ::/ </dev/null; rm -r new")
    }

    func putInSource(_ files: [String: String]) throws {
        for (path, text) in files { try put(text, at: "My OC/\(path)") }
    }

    /// The config.plist in the folder as it is, or an empty one.
    func sourceConfig() async throws -> ConfigFile {
        let bytes = (try? Data(contentsOf: URL(filePath: source.path).appending(path: "config.plist"))) ?? Data()
        return ConfigFile(bytes: Array(bytes), digest: FileDigest("not used"))
    }

    /// All files on the working copy with their contents, as seen by mtools.
    func list(_ image: Image) throws -> [String] {
        try sh("export LC_ALL=C.UTF-8; rm -rf out; mkdir out; mcopy -s -n -i '\(folders.image(image).path)' '::/*' out/; cd out; find . -type f | sort | while read -r f; do echo \"${f#./}=$(cat \"$f\")\"; done")
            .split(separator: "\n").map(String.init)
    }

    @discardableResult
    static func shell(_ script: String) throws -> String {
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(filePath: "/bin/bash")
        process.arguments = ["-c", "set -e; " + script]
        process.standardOutput = pipe
        try process.run()
        let output = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw ShellFailed(script: script) }
        return String(decoding: output, as: UTF8.self)
    }

    struct ShellFailed: Error { let script: String }

    /// A saved backup of the partition.
    func backup(in other: FileBackupStore? = nil) async throws -> Backup {
        let store = other ?? store
        let draft = try await store.newDraft()
        let digest = try await device.copy(partition, to: draft) { _ in }
        let backup = Backup(id: draft.id, partition: partition.id, size: partition.size, digest: digest, createdAt: Timestamp(secondsSince1970: 1_798_000_000), isKnownGood: false)
        try await store.save(backup)
        return backup
    }

    /// Changes the working copy like an edit would, and returns the request to write it.
    func edited(_ backup: Backup, adding folder: String? = nil) async throws -> WriteRequest {
        let work = folders.image(.workingCopy(backup)).path
        try sh("cp '\(folders.image(.original(backup)).path)' '\(work)'; chmod u+w '\(work)'; echo new > new.txt; mcopy -i '\(work)' new.txt ::/EFI/new.txt")
        if let folder {
            let folders = folder.split(separator: "/").indices.map { "'::/" + folder.split(separator: "/")[...$0].joined(separator: "/") + "'" }.dropFirst()
            try sh("mmd -D s -i '\(work)' \(folders.joined(separator: " ")) </dev/null || true; mdir -i '\(work)' '::\(folder)' >/dev/null")
        }
        let digest = FileDigest(try sh("sha256sum '\(work)'").split(separator: " ")[0].description)
        var session = try EditSession(partition: partition, backup: backup)
        let edit = try session.startEdit()
        session.finishEdit(edit, plan: .ready, report: CheckReport(Dictionary(uniqueKeysWithValues: Check.allCases.map { ($0, []) })), image: digest)
        return try session.writeRequest(connected: PartitionList([partition]))
    }

    func deviceDigest() throws -> FileDigest {
        FileDigest(try sh("sha256sum \"$DEVICE\"").split(separator: " ")[0].description)
    }
}
