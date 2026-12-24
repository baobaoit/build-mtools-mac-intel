import BaoEFIApplication
import BaoEFIDomain
import BaoEFIInfrastructure
import Foundation
import Testing

private let liveTests = ProcessInfo.processInfo.environment["BAOEFI_LIVE_TESTS"] == "1"

/// The whole work of the app with real tools and an official OpenCore release:
/// copy, recognize, edit, write and restore. The partition is compared byte for byte.
struct FullFlow {
    let tools: Toolbox
    let folders: AppFolders
    let device: String
    /// Runs a script; `$OC` is an unpacked OpenCore release.
    let sh: (String) throws -> String
    let deviceDigest: () throws -> FileDigest

    func run() async throws {
        let partitions = DiskutilPartitions(tools: tools), efi = EFISafeDevice(tools: tools, folders: folders)
        let store = FileBackupStore(folders: folders), images = MtoolsImageStore(tools: tools, folders: folders)
        let releases = GitHubReleases(tools: tools, folders: folders), validator = OCValidate(tools: tools, folders: folders)
        let time = SystemTime()

        let partition = try #require(PartitionList(try await partitions.partitions()).entry(forDevice: device)?.partition)
        let original = try deviceDigest()

        // Copy and recognize.
        let copied = try await CopyEFI(partitions: partitions, device: efi, backups: store, images: images, time: time)(partition.id)
        #expect(copied.session.backup.digest == original)
        #expect(copied.warnings.isEmpty)
        let readiness = try await PrepareOpenCore(images: images, releases: releases, validator: validator)(for: copied.session.backup)
        let build = OpenCoreBuild(version: OpenCoreVersion("1.0.8")!, type: .release)
        #expect(readiness == .ready(build))

        // Edit: a new config.plist with one kext, which is not on the EFI yet.
        let source = FolderPath(folders.root.deletingLastPathComponent().appending(path: "My OC").path)
        try makeSource(source, kext: "Lilu.kext")
        let (session, result) = try await PrepareEdit(folders: FolderReader(), images: images, releases: releases, validator: validator)(copied.session, folder: source, openCore: build)
        let edit = try result.get()
        #expect(edit.report.problems == [])
        #expect(edit.report.passed)
        #expect(edit.plan.toWrite.map { "\($0.path)" } == ["config.plist", "Kexts/Lilu.kext"])

        // Write.
        let write = WriteEFI(partitions: partitions, device: efi, backups: store, images: images)
        let (_, outcome) = try await write(session)
        let writeLog = await efi.log(of: copied.session.backup)
        #expect(outcome == .written, "\(writeLog)")
        let written = try deviceDigest()
        #expect(written != original)

        // Restore EFI/OC. It first makes a backup of what is there, read back from the partition.
        let restore = RestoreBackup(partitions: partitions, device: efi, backups: store, images: images, time: time)
        let openCore = try await restore(copied.session.backup)
        let openCoreLog = await efi.log(of: openCore.write.backup)
        #expect(openCore.outcome == .restored, "\(openCoreLog)")
        #expect(openCore.write.backup.digest == written)
        let edited = try await images.contents(of: .original(openCore.write.backup))
        #expect(edited.contents(of: EFIPath("Kexts/Lilu.kext"))?.count == 2, "the kext was really on the partition")
        #expect(try await store.backups().count == 2)

        // Restore the whole partition, byte for byte.
        let whole = try await restore(copied.session.backup, .wholePartition(current: openCore.write.backup))
        let wholeLog = await efi.log(of: copied.session.backup)
        #expect(whole.outcome == .restored, "\(wholeLog)")
        #expect(try deviceDigest() == original)
        #expect(try await store.pendingWrite() == nil)
        #expect(try await store.backups().count == 2)
    }

    private func makeSource(_ folder: FolderPath, kext: String) throws {
        let url = URL(filePath: folder.path), contents = url.appending(path: "Kexts/\(kext)/Contents")
        try FileManager.default.createDirectory(at: contents.appending(path: "MacOS"), withIntermediateDirectories: true)
        try FileSamples.machO.write(to: contents.appending(path: "MacOS/Lilu"))
        try PropertyListSerialization.data(fromPropertyList: ["CFBundleIdentifier": "as.vit9696.Lilu"], format: .xml, options: 0).write(to: contents.appending(path: "Info.plist"))

        let sample = URL(filePath: try sh("echo \"$OC/Docs/Sample.plist\"").trimmingCharacters(in: .newlines))
        var config = try #require(try PropertyListSerialization.propertyList(from: Data(contentsOf: sample), format: nil) as? [String: Any])
        func change(_ section: String, _ key: String, _ body: ([[String: Any]]) -> [[String: Any]]) throws {
            var values = try #require(config[section] as? [String: Any])
            values[key] = body(try #require(values[key] as? [[String: Any]]))
            config[section] = values
        }
        try change("Kernel", "Add") { $0.filter { $0["BundlePath"] as? String == kext } }
        try change("ACPI", "Add") { _ in [] }
        try change("Misc", "Tools") { _ in [] }
        // The sample turns Vault on, which this app refuses.
        var misc = try #require(config["Misc"] as? [String: Any]), security = try #require(misc["Security"] as? [String: Any])
        security["Vault"] = "Optional"
        misc["Security"] = security
        config["Misc"] = misc
        try change("UEFI", "Drivers") { $0.filter { $0["Path"] as? String == "OpenRuntime.efi" } }
        try PropertyListSerialization.data(fromPropertyList: config, format: .xml, options: 0).write(to: url.appending(path: "config.plist"))
    }

    static let getOpenCore = """
        mkdir -p oc && cd oc && curl -sSfL -o r.zip https://github.com/acidanthera/OpenCorePkg/releases/download/1.0.8/OpenCore-1.0.8-RELEASE.zip && unzip -q r.zip && cd ..
        mkdir -p start/EFI/OC/Drivers start/EFI/OC/Kexts start/EFI/BOOT
        cp oc/X64/EFI/OC/OpenCore.efi start/EFI/OC/; cp oc/X64/EFI/OC/Drivers/OpenRuntime.efi start/EFI/OC/Drivers/; cp oc/X64/EFI/BOOT/BOOTx64.efi start/EFI/BOOT/
        cp oc/Docs/Sample.plist start/EFI/OC/config.plist
        """
}

@Suite("T3.12 The whole flow with stand-ins for macOS commands", .enabled(if: StandIns.isSupported && liveTests))
struct StandInFlowTests {
    @Test("Copy, edit, write and restore", .timeLimit(.minutes(2)))
    func flow() async throws {
        let mac = try StandIns()
        let disks = [Diskutil.Disk(id: "disk9", name: "Test", bus: "USB", isInternal: false, partitions: [.init(content: "EFI", uuid: "U-1")])]
        try mac.put(Diskutil.list(disks), at: "diskutil/list")
        for (device, answer) in try Diskutil.info(disks) { try mac.put(answer.replacing("209715200", with: "8388608"), at: "diskutil/\(device)") }
        try mac.fake("diskutil", "case \"$1\" in list) cat '\(mac.folder.path)/diskutil/list' ;; info) cat \"\(mac.folder.path)/diskutil/$3\" ;; esac")
        try mac.sh(FullFlow.getOpenCore + "\nmdeltree -i \"$DEVICE\" ::/EFI; mcopy -s -Q -i \"$DEVICE\" start/EFI ::/")
        let flow = FullFlow(tools: mac.tools, folders: mac.folders, device: "disk9s1", sh: { try mac.sh("OC=\"$PWD/oc\"; \($0)") }, deviceDigest: mac.deviceDigest)
        try await flow.run()
    }
}

/// Started by tests/app.sh, which provides a virtual disk. Never uses a physical one.
@Suite("T3.12 The whole flow on a virtual disk", .serialized, .enabled(if: ProcessInfo.processInfo.environment["BAOEFI_TEST_DISK"] != nil))
struct DiskImageTests {
    let disk = ProcessInfo.processInfo.environment["BAOEFI_TEST_DISK"] ?? ""
    let work = URL(filePath: ProcessInfo.processInfo.environment["BAOEFI_TEST_FOLDER"] ?? "/nonexistent")
    var tools: Toolbox {
        Toolbox(efiSafe: StandIns.repository.appending(path: "scripts/efi-safe").path, path: ProcessInfo.processInfo.environment["BAOEFI_TEST_PATH"] ?? "")
    }

    private func sh(_ script: String) throws -> String {
        try StandIns.shell("cd '\(work.path)'; export PATH=\"$BAOEFI_TEST_PATH\" OC=\"$PWD/oc\"; \(script)")
    }

    @Test("Copy, edit, write and restore", .timeLimit(.minutes(16)))
    func flow() async throws {
        _ = try sh(FullFlow.getOpenCore + "\nsudo dd if=/dev/r\(disk)s1 of=efi.img bs=1m; sudo chmod 666 efi.img; mdeltree -i efi.img ::/EFI || true; mcopy -s -Q -i efi.img start/EFI ::/; sudo dd if=efi.img of=/dev/r\(disk)s1 bs=1m")
        let flow = FullFlow(tools: tools, folders: AppFolders(root: work.appending(path: "Application Support")), device: "\(disk)s1", sh: sh) {
            FileDigest(try sh("sudo dd if=/dev/r\(disk)s1 bs=1m | shasum -a 256").prefix(64).description)
        }
        try await flow.run()
    }

    @Test("Connecting and removing a drive is noticed", .timeLimit(.minutes(3)))
    func changes() async throws {
        let changes = await DiskutilPartitions(tools: tools).changes(), count = Counter()
        let listener = Task { for await _ in changes { await count.add() } }
        defer { listener.cancel() }

        // The drives that are already there are reported first.
        try await Task.sleep(for: .seconds(5))
        for script in [
            "hdiutil create -size 10m -type UDIF -layout NONE small >/dev/null; hdiutil attach -nomount small.dmg | awk 'NR==1{print $1}' > small.txt",
            "hdiutil detach $(cat small.txt) >/dev/null",
        ] {
            let before = await count.value
            _ = try sh(script)
            for _ in 1...20 where await count.value == before { try await Task.sleep(for: .seconds(1)) }
            #expect(await count.value > before, "\(script)")
        }
    }

    private actor Counter {
        var value = 0
        func add() { value += 1 }
    }

    @Test("File names outside ASCII survive on the EFI")
    func names() async throws {
        let folders = AppFolders(root: work.appending(path: "Names")), images = MtoolsImageStore(tools: tools, folders: folders)
        _ = try sh("mkdir -p Names/Backups/names 'Names OC/ACPI'; mformat -C -i Names/Backups/names/original.img -T 16384 ::; printf new > 'Names OC/ACPI/SSDT-Tiếng Việt.aml'")
        let digest = FileDigest(try sh("shasum -a 256 Names/Backups/names/original.img").prefix(64).description)
        let backup = Backup(id: "names", partition: PartitionID("1"), size: 8_388_608, digest: digest, createdAt: Timestamp(secondsSince1970: 0), isKnownGood: false)
        let path = EFIPath("ACPI/SSDT-Tiếng Việt.aml")
        try await images.makeWorkingCopy(of: backup)
        try await images.apply([.init(path: path, action: .add)], from: FolderPath(work.appending(path: "Names OC").path), toWorkingCopyOf: backup)
        #expect(try await images.contents(of: .workingCopy(backup)).paths == [path])
        #expect(try await images.fileSystemError(in: .workingCopy(backup)) == nil)
    }

    @Test("Finds the releases on GitHub", .timeLimit(.minutes(5)))
    func releases() async throws {
        let folders = AppFolders(root: work.appending(path: "Releases"))
        // GitHub allows only a few requests an hour from an address that many people share.
        await withKnownIssue(isIntermittent: true) {
            let newest = try await GitHubReleases(tools: tools, folders: folders).update().newestVersion
            #expect(newest.map { $0 >= OpenCoreVersion("1.0.8")! } == true)
        }
    }
}
