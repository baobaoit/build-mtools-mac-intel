import BaoEFIApplication
import BaoEFIDomain
import BaoEFIInfrastructure
import Foundation
import Testing

private let liveTests = ProcessInfo.processInfo.environment["BAOEFI_LIVE_TESTS"] == "1"

/// The whole work of the app with real tools and an official OpenCore release:
/// copy, recognize, edit, write and restore. The partition is compared byte for byte.
///
/// Its config.plist and the one in the folder both have Target 65, so the result shows which rules the drive got.
/// The folder has the sample serial numbers of OpenCore, and the partition has made-up ones.
struct FullFlow {
    let tools: Toolbox
    let folders: AppFolders
    let device: String
    /// Runs a script; `$OC` is an unpacked OpenCore release.
    let sh: (String) throws -> String
    let deviceDigest: () throws -> FileDigest
    /// The config.plist on the partition.
    let deviceConfig: () throws -> String

    func run() async throws {
        let partitions = DiskutilPartitions(tools: tools), efi = EFISafeDevice(tools: tools, folders: folders)
        let store = FileBackupStore(folders: folders), images = MtoolsImageStore(tools: tools, folders: folders)
        let releases = GitHubReleases(tools: tools, folders: folders), validator = OCValidate(tools: tools, folders: folders)
        let time = SystemTime(), editor = ConfigPlistEditor()

        let partition = try #require(PartitionList(try await partitions.partitions()).entry(forDevice: device)?.partition)
        let original = try deviceDigest(), originalConfig = try deviceConfig()
        let isSSD = partition.connection != .usb
        func settings() async throws -> DriveValues { await editor.values(in: file(try deviceConfig())) }
        #expect(try await settings().target == 65)
        #expect(try await settings().serials == Self.serials)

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
        let (session, result) = try await PrepareEdit(folders: FolderReader(), images: images, configs: editor, releases: releases, validator: validator)(copied.session, folder: source, openCore: build)
        let edit = try result.get()
        #expect(edit.report.problems == [])
        #expect(edit.report.passed)
        #expect(edit.plan.toWrite.map { "\($0.path)" } == ["config.plist", "Kexts/Lilu.kext"])
        #expect(edit.settings.result(of: .target) == (isSSD ? .setTo(3) : .unchanged))
        #expect(edit.settings.result(of: .applePanic) == (isSSD ? .keep : .useFolder))
        #expect(edit.settings.result(of: .serials) == .keep)

        // Write.
        let write = WriteEFI(partitions: partitions, device: efi, backups: store, images: images)
        let (_, outcome) = try await write(session)
        let writeLog = await efi.log(of: copied.session.backup)
        #expect(outcome == .written, "\(writeLog)")
        let written = try deviceDigest()
        #expect(written != original)
        // The partition has the config.plist of the folder, except for the settings of the drive.
        let folderConfig = try String(contentsOf: URL(filePath: source.path).appending(path: "config.plist"), encoding: .utf8)
        #expect(try await settings() == DriveValues(target: isSSD ? 3 : 65, applePanic: !isSSD, serials: Self.serials, model: "iMac19,1", isAutomatic: true))
        #expect(try await editor.isSame(file(deviceConfig()), as: file(folderConfig)))
        #expect(folderConfig.contains("W00000000001"), "the folder is as it was")

        // Restore EFI/OC. It first makes a backup of what is there, read back from the partition.
        let restore = RestoreBackup(partitions: partitions, device: efi, backups: store, images: images, configs: editor, time: time)
        let scope = try await restore.check(copied.session.backup)
        #expect(scope == .openCore(isSSD ? .setTo3(from: 65) : .asInBackup))
        let openCore = try await restore(copied.session.backup, scope)
        let openCoreLog = await efi.log(of: openCore.write.backup)
        #expect(openCore.outcome == .restored, "\(openCoreLog)")
        #expect(openCore.write.backup.digest == written)
        #expect(openCore.write.setsTarget == isSSD)
        #expect(try deviceConfig() == (isSSD ? originalConfig.replacing("<integer>65</integer>", with: "<integer>3</integer>") : originalConfig))
        let edited = try await images.contents(of: .original(openCore.write.backup))
        #expect(edited.contents(of: EFIPath("Kexts/Lilu.kext"))?.count == 2, "the kext was really on the partition")
        #expect(try await store.backups().count == 2)

        // Restore the whole partition, byte for byte.
        let whole = try await restore(copied.session.backup, .wholePartition(current: openCore.write.backup))
        let wholeLog = await efi.log(of: copied.session.backup)
        #expect(whole.outcome == .restored, "\(wholeLog)")
        #expect(try deviceDigest() == original)
        #expect(await restore.unsuitedTarget(after: copied.session.backup) == (isSSD ? .init(value: 65, canBeSet: true) : nil))
        #expect(try await store.pendingWrite() == nil)
        #expect(try await store.backups().count == 2)
    }

    /// Made up, like everything in these tests.
    static let serials = SerialNumbers(mlb: "C02TESTTESTTEST01", rom: [0, 1, 2, 3, 4, 5], serialNumber: "C02TESTTEST1", uuid: "11111111-2222-4333-8444-555555555555")

    private func file(_ text: String) -> ConfigFile { ConfigFile(bytes: Array(text.utf8), digest: FileDigest("not used")) }

    func makeSource(_ folder: FolderPath, kext: String) throws {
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
        var debug = try #require(misc["Debug"] as? [String: Any])
        debug["Target"] = 65
        debug["ApplePanic"] = true
        misc["Debug"] = debug
        config["Misc"] = misc
        try change("UEFI", "Drivers") { $0.filter { $0["Path"] as? String == "OpenRuntime.efi" } }
        try PropertyListSerialization.data(fromPropertyList: config, format: .xml, options: 0).write(to: url.appending(path: "config.plist"))
    }

    static let getOpenCore = """
        mkdir -p oc && cd oc && curl -sSfL -o r.zip https://github.com/acidanthera/OpenCorePkg/releases/download/1.0.8/OpenCore-1.0.8-RELEASE.zip && unzip -q r.zip && cd ..
        mkdir -p start/EFI/OC/Drivers start/EFI/OC/Kexts start/EFI/BOOT
        cp oc/X64/EFI/OC/OpenCore.efi start/EFI/OC/; cp oc/X64/EFI/OC/Drivers/OpenRuntime.efi start/EFI/OC/Drivers/; cp oc/X64/EFI/BOOT/BOOTx64.efi start/EFI/BOOT/
        sed -e '/<key>Target</{n;s/>3</>65</;}' -e s/M0000000000000001/C02TESTTESTTEST01/ -e s/W00000000001/C02TESTTEST1/ -e s/ESIzRFVm/AAECAwQF/ \
            -e s/00000000-0000-0000-0000-000000000000/11111111-2222-4333-8444-555555555555/ oc/Docs/Sample.plist > start/EFI/OC/config.plist
        """
}

@Suite("T3.12 The whole flow with stand-ins for macOS commands", .enabled(if: StandIns.isSupported && liveTests))
struct StandInFlowTests {
    /// A partition with an official release of OpenCore.
    private func prepare(isUSB: Bool) throws -> (StandIns, FullFlow) {
        let mac = try StandIns()
        let disks = [Diskutil.Disk(id: "disk9", name: "Test", bus: isUSB ? "USB" : "PCI-Express", isInternal: !isUSB, partitions: [.init(content: "EFI", uuid: "U-1")])]
        try mac.put(Diskutil.list(disks), at: "diskutil/list")
        for (device, answer) in try Diskutil.info(disks) { try mac.put(answer.replacing("209715200", with: "8388608"), at: "diskutil/\(device)") }
        try mac.fake("diskutil", "case \"$1\" in list) cat '\(mac.folder.path)/diskutil/list' ;; info) cat \"\(mac.folder.path)/diskutil/$3\" ;; esac")
        try mac.sh(FullFlow.getOpenCore + "\nmdeltree -i \"$DEVICE\" ::/EFI; mcopy -s -Q -i \"$DEVICE\" start/EFI ::/")
        let flow = FullFlow(tools: mac.tools, folders: mac.folders, device: "disk9s1", sh: { try mac.sh("OC=\"$PWD/oc\"; \($0)") }, deviceDigest: mac.deviceDigest) {
            try mac.sh("mcopy -n -i \"$DEVICE\" ::/EFI/OC/config.plist -")
        }
        return (mac, flow)
    }

    @Test("Copy, edit, write and restore, on a USB drive and on an SSD", .timeLimit(.minutes(2)), arguments: [true, false])
    func flow(isUSB: Bool) async throws {
        try await prepare(isUSB: isUSB).1.run()
    }

    @Test("Sample serial numbers on both sides are refused, although ocvalidate has nothing against them (AT-07)", .timeLimit(.minutes(2)))
    func samples() async throws {
        let (mac, flow) = try prepare(isUSB: false)
        try mac.sh("mdel -i \"$DEVICE\" ::/EFI/OC/config.plist; mcopy -i \"$DEVICE\" oc/Docs/Sample.plist ::/EFI/OC/config.plist")
        let releases = GitHubReleases(tools: mac.tools, folders: mac.folders), validator = OCValidate(tools: mac.tools, folders: mac.folders)
        let backup = try await mac.backup(), before = try mac.deviceDigest(), partition = try #require(try await DiskutilPartitions(tools: mac.tools).partitions().first)
        _ = try await PrepareOpenCore(images: mac.images, releases: releases, validator: validator)(for: backup)
        try flow.makeSource(mac.source, kext: "Lilu.kext")
        let (session, result) = try await PrepareEdit(folders: FolderReader(), images: mac.images, configs: ConfigPlistEditor(), releases: releases, validator: validator)(
            EditSession(partition: partition, backup: backup), folder: mac.source, openCore: OpenCoreBuild(version: OpenCoreVersion("1.0.8")!, type: .release)
        )
        let report = try result.get().report
        #expect(report.problems == [.noRealSerials(onEFI: [.mlb, .rom, .serialNumber, .uuid], inFolder: [.mlb, .rom, .serialNumber, .uuid])])
        #expect(report.notRun.isEmpty)
        let write = WriteEFI(partitions: DiskutilPartitions(tools: mac.tools), device: mac.device, backups: mac.store, images: mac.images)
        await #expect(throws: WriteRefusal.checksFailed) { try await write(session) }
        #expect(try mac.deviceDigest() == before)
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

    @Test("Copy, edit, write and restore", .timeLimit(.minutes(24)))
    func flow() async throws {
        _ = try sh(FullFlow.getOpenCore + "\nsudo dd if=/dev/r\(disk)s1 of=efi.img bs=1m; sudo chmod 666 efi.img; mdeltree -i efi.img ::/EFI || true; mcopy -s -Q -i efi.img start/EFI ::/; sudo dd if=efi.img of=/dev/r\(disk)s1 bs=1m")
        let flow = FullFlow(tools: tools, folders: AppFolders(root: work.appending(path: "Application Support")), device: "\(disk)s1", sh: sh) {
            FileDigest(try sh("sudo dd if=/dev/r\(disk)s1 bs=1m | shasum -a 256").prefix(64).description)
        } deviceConfig: {
            try sh("sudo dd if=/dev/r\(disk)s1 of=now.img bs=1m; sudo chmod 666 now.img; mcopy -n -i now.img ::/EFI/OC/config.plist -")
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
        try await images.apply([.init(path: path, action: .add)], from: FolderPath(work.appending(path: "Names OC").path), config: ConfigFile(bytes: [], digest: .emptyFile), toWorkingCopyOf: backup)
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
