import BaoEFIApplication
import BaoEFIDomain
import BaoEFIInfrastructure
import Foundation
import Testing

@Suite("T3.6 Changing an image", .enabled(if: StandIns.isSupported))
struct ImageStoreTests {
    let mac: StandIns
    init() throws { mac = try StandIns() }

    private func change(_ path: String, _ action: ChangePlan.Action) -> ChangePlan.Change { .init(path: EFIPath(path), action: action) }

    /// Applies changes to a fresh working copy and returns its files.
    private func apply(_ changes: [ChangePlan.Change]) async throws -> [String] {
        let backup = try await mac.backup()
        try await mac.images.makeWorkingCopy(of: backup)
        try await mac.images.apply(changes, from: mac.source, config: try await mac.sourceConfig(), toWorkingCopyOf: backup)
        #expect(try await mac.images.fileSystemError(in: .workingCopy(backup)) == nil)
        #expect(await mac.store.digest(of: backup) == backup.digest, "the backup itself never changes")
        return try mac.list(.workingCopy(backup))
    }

    @Test("Lists the files in EFI/OC")
    func contents() async throws {
        try mac.putOnEFI(["config.plist": "x", "Kexts/A.kext/Contents/Info.plist": "", "ACPI/Tiếng Việt.aml": "y"])
        try mac.sh("mmd -i \"$DEVICE\" ::/EFI/OC/Kexts/Empty.kext")
        let tree = try await mac.images.contents(of: .original(try await mac.backup()))
        #expect(tree.paths == [EFIPath("config.plist"), EFIPath("Kexts/A.kext/Contents/Info.plist"), EFIPath("ACPI/Tiếng Việt.aml")])
        #expect(tree[EFIPath("Kexts/A.kext/Contents/Info.plist")] == .emptyFile)
        #expect(tree.kexts(in: EFIPath("Kexts")) == [EFIPath("A.kext"), EFIPath("Empty.kext")])
    }

    @Test("An EFI without OpenCore, or without any file, has no files in EFI/OC", arguments: [true, false])
    func withoutOpenCore(isEmpty: Bool) async throws {
        if isEmpty { try mac.sh("mrd -i \"$DEVICE\" ::/EFI") }
        #expect(try await mac.images.contents(of: .original(try await mac.backup())).paths == [])
    }

    @Test("An image that is not a file system is an error, not an empty EFI")
    func unreadable() async throws {
        let backup = try await mac.backup()
        try mac.sh("f='\(mac.folders.image(.original(backup)).path)'; chmod u+w \"$f\"; head -c 8388608 /dev/zero > \"$f\"")
        await #expect(throws: (any Error).self) { try await mac.images.contents(of: .original(backup)) }
    }

    @Test("Files that cannot be read are an error, not missing files")
    func partlyUnreadable() async throws {
        try mac.putOnEFI(["config.plist": "x"])
        let backup = try await mac.backup()
        try mac.fake("mcopy", "/usr/bin/mcopy \"$@\"; echo 'Streamcache allocation problem' >&2; exit 1")
        await #expect(throws: ToolFailure.self) { try await mac.images.contents(of: .original(backup)) }
        await #expect(throws: ToolFailure.self) { try await mac.images.damagedFiles(in: .original(backup)) }
    }

    @Test("Update removes the whole old kext before it copies the new one")
    func update() async throws {
        try mac.putOnEFI(["Kexts/A.kext/Contents/Info.plist": "old", "Kexts/A.kext/Contents/old.txt": "old", "Kexts/B.kext/Contents/Info.plist": "keep"])
        try mac.putInSource(["Kexts/A.kext/Contents/Info.plist": "new", "Kexts/A.kext/Contents/.DS_Store": "x"])
        #expect(try await apply([change("Kexts/A.kext", .update)]) == ["EFI/OC/Kexts/A.kext/Contents/Info.plist=new", "EFI/OC/Kexts/B.kext/Contents/Info.plist=keep"])
    }

    @Test("Replace, add and remove, and nothing else changes")
    func all() async throws {
        try mac.putOnEFI(["config.plist": "old", "ACPI/1.aml": "1", "Kexts/Old.kext/Contents/Info.plist": "x", "Resources/a.png": "a"])
        try mac.putInSource(["config.plist": "new", "ACPI/2.aml": "2", "ACPI/ignored.aml": "x", "Drivers/D.efi": "d"])
        let files = try await apply([change("config.plist", .replace), change("ACPI/2.aml", .add), change("Drivers/D.efi", .add), change("Kexts/Old.kext", .remove)])
        #expect(files == ["EFI/OC/ACPI/1.aml=1", "EFI/OC/ACPI/2.aml=2", "EFI/OC/Drivers/D.efi=d", "EFI/OC/Resources/a.png=a", "EFI/OC/config.plist=new"])
    }

    @Test("Letter case may differ between the folder and the EFI")
    func letterCase() async throws {
        try mac.putOnEFI(["Kexts/LILU.kext/Contents/Info.plist": "old", "Kexts/B.kext/Contents/Info.plist": "b"])
        try mac.putInSource(["kexts/Lilu.kext/Contents/Info.plist": "new"])
        let files = try await apply([change("Kexts/lilu.kext", .update)])
        #expect(files.map { $0.lowercased() } == ["efi/oc/kexts/b.kext/contents/info.plist=b", "efi/oc/kexts/lilu.kext/contents/info.plist=new"])
    }

    @Test("Names with special characters", arguments: ["Tiếng Việt", "New [1]", "a b (2) & $x", "#1 'x'", "x^{y}~!@"])
    func names(name: String) async throws {
        try mac.putOnEFI(["Kexts/\(name.replacing("'", with: "’")).kext/Contents/Info.plist": "old", "Kexts/N.kext/Contents/Info.plist": "keep"])
        let folder = URL(filePath: mac.source.path).appending(path: "Kexts/\(name.replacing("'", with: "’")).kext/Contents")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("new".utf8).write(to: folder.appending(path: "Info.plist"))
        let path = "Kexts/\(name.replacing("'", with: "’")).kext"
        #expect(Set(try await apply([change(path, .update)])) == ["EFI/OC/\(path)/Contents/Info.plist=new", "EFI/OC/Kexts/N.kext/Contents/Info.plist=keep"])
        #expect(try await apply([change(path, .remove)]) == ["EFI/OC/Kexts/N.kext/Contents/Info.plist=keep"])
    }

    @Test("T10.10 An upgrade copies OpenCore.efi byte by byte, and neither BOOTx64.efi nor Tools", arguments: ["OpenCore.efi", "opencore.EFI"])
    func openCore(name: String) async throws {
        try mac.sh("mmd -i \"$DEVICE\" ::/EFI/BOOT; echo boot > b; mcopy -i \"$DEVICE\" b ::/EFI/BOOT/BOOTx64.efi")
        try mac.putOnEFI(["OpenCore.efi": "old", "Tools/Shell.efi": "old", "config.plist": "c"])
        try mac.putInSource(["Tools/Shell.efi": "new", "config.plist": "c"])
        try mac.sh("head -c 300001 /dev/urandom | base64 -w 0 > 'My OC/\(name)'")
        let backup = try await mac.backup()
        try await mac.images.makeWorkingCopy(of: backup)
        try await mac.images.apply([change("OpenCore.efi", .update)], from: mac.source, config: try await mac.sourceConfig(), toWorkingCopyOf: backup)
        #expect(try await mac.images.fileSystemError(in: .workingCopy(backup)) == nil)
        #expect(try mac.list(.workingCopy(backup)).filter { !$0.lowercased().contains("opencore.efi=") } == ["EFI/BOOT/BOOTx64.efi=boot", "EFI/OC/Tools/Shell.efi=old", "EFI/OC/config.plist=c"])
        let digest = FileDigest(try mac.sh("sha256sum 'My OC/\(name)'").prefix(64).description)
        #expect(try await mac.images.contents(of: .workingCopy(backup))[EFIPath("OpenCore.efi")] == digest)
    }

    @Test("T10.10 Files for Resources, also into folders that the EFI does not have, and nothing else from there")
    func resources() async throws {
        try mac.putOnEFI(["Resources/Font/own.png": "own", "Resources/Font/empty.png": ""])
        let new = "Resources/Image/Acidanthera/GoldenGate/CapsLock.icns"
        try mac.putInSource([new: "new", "Resources/Image/Acidanthera/GoldenGate/Other.icns": "x", "Resources/font/own.png": "x", "Resources/font/empty.png": "full"])
        try mac.sh("ln -s x 'My OC/Resources/Audio'")
        #expect(try await apply([change("Resources/Font/empty.png", .update), change(new, .add)]) == [
            "EFI/OC/Resources/Font/empty.png=full", "EFI/OC/Resources/Font/own.png=own", "EFI/OC/\(new)=new",
        ])
    }

    @Test("T10.10 Without an upgrade, a link in Resources or instead of OpenCore.efi does not matter")
    func linksWithoutUpgrade() async throws {
        try mac.putInSource(["config.plist": "new", "Resources/Image/a": "x"])
        try mac.sh("ln -s a 'My OC/Resources/Image/b'; ln -s x 'My OC/OpenCore.efi'")
        #expect(try await apply([change("config.plist", .add)]) == ["EFI/OC/config.plist=new"])
    }

    /// The comparison with the plan then reports the file.
    @Test("T10.10 A file that has become a link since the folder was read is not copied")
    func becameLink() async throws {
        try mac.putOnEFI(["OpenCore.efi": "old", "config.plist": "c"])
        try mac.putInSource(["other": "new"])
        try mac.sh("ln -s other 'My OC/OpenCore.efi'")
        #expect(try await apply([change("OpenCore.efi", .update)]) == ["EFI/OC/config.plist=c"])
    }

    @Test("T10.10 The space for an upgrade is counted, too")
    func fullByUpgrade() async throws {
        try mac.sh("mkdir -p 'My OC'; head -c 9000000 /dev/zero > 'My OC/OpenCore.efi'")
        let backup = try await mac.backup()
        try await mac.images.makeWorkingCopy(of: backup)
        await #expect { try await mac.images.apply([change("OpenCore.efi", .add)], from: mac.source, config: try await mac.sourceConfig(), toWorkingCopyOf: backup) } throws: { error in
            guard case .full(let needed, let available)? = error as? ApplyFailure else { return false }
            return needed > 9_000_000 && needed < 9_100_000 && available > 8_000_000 && available < 8_388_608
        }
    }

    @Test("When the EFI is too small, it says how much is needed and free")
    func full() async throws {
        try mac.sh("mkdir -p 'My OC/Kexts/Big.kext'; head -c 9000000 /dev/zero > 'My OC/Kexts/Big.kext/big'")
        let backup = try await mac.backup()
        try await mac.images.makeWorkingCopy(of: backup)
        await #expect { try await mac.images.apply([change("Kexts/Big.kext", .add)], from: mac.source, config: try await mac.sourceConfig(), toWorkingCopyOf: backup) } throws: { error in
            guard case .full(let needed, let available)? = error as? ApplyFailure else { return false }
            return needed > 9_000_000 && needed < 9_100_000 && available > 8_000_000 && available < 8_388_608
        }
    }

    @Test("Space of an old kext counts as free for the new one")
    func reuse() async throws {
        try mac.sh("mkdir -p new/EFI/OC/Kexts/Big.kext 'My OC/Kexts/Big.kext'; head -c 5000000 /dev/zero | tee new/EFI/OC/Kexts/Big.kext/big > 'My OC/Kexts/Big.kext/big'; mcopy -s -Q -i \"$DEVICE\" new/EFI ::/")
        let backup = try await mac.backup()
        try await mac.images.makeWorkingCopy(of: backup)
        try await mac.images.apply([change("Kexts/Big.kext", .update)], from: mac.source, config: try await mac.sourceConfig(), toWorkingCopyOf: backup)
    }

    @Test("Many small files are counted by the space they really take")
    func smallFiles() async throws {
        try mac.sh("mkdir -p 'My OC/Kexts/Many.kext'; cd 'My OC/Kexts/Many.kext'; for i in $(seq 4200); do echo x > $i; done")
        let backup = try await mac.backup()
        try await mac.images.makeWorkingCopy(of: backup)
        await #expect { try await mac.images.apply([change("Kexts/Many.kext", .add)], from: mac.source, config: try await mac.sourceConfig(), toWorkingCopyOf: backup) } throws: { error in
            guard case .full(let needed, let available)? = error as? ApplyFailure else { return false }
            return needed > available
        }
    }

    @Test("A working copy starts from the backup every time, and can be thrown away")
    func workingCopy() async throws {
        try mac.putOnEFI(["config.plist": "old"])
        try mac.putInSource(["config.plist": "new"])
        let backup = try await mac.backup()
        #expect(await mac.images.digest(of: .workingCopy(backup)) == nil)
        for _ in 1...2 {
            try await mac.images.makeWorkingCopy(of: backup)
            #expect(await mac.images.digest(of: .workingCopy(backup)) == backup.digest)
            try await mac.images.apply([change("config.plist", .replace)], from: mac.source, config: try await mac.sourceConfig(), toWorkingCopyOf: backup)
            #expect(await mac.images.digest(of: .workingCopy(backup)) != backup.digest)
        }
        await mac.images.deleteWorkingCopy(of: backup)
        #expect(await mac.images.digest(of: .workingCopy(backup)) == nil)
        #expect(await mac.images.digest(of: .original(backup)) == backup.digest)
    }

    @Test("No working copy is made from a backup that has changed")
    func changedBackup() async throws {
        let backup = try await mac.backup()
        try mac.sh("f='\(mac.folders.image(.original(backup)).path)'; chmod u+w \"$f\"; printf x | dd of=\"$f\" bs=1 seek=5000000 conv=notrunc 2>/dev/null")
        await #expect(throws: Backup.Unusable.fileChanged) { try await mac.images.makeWorkingCopy(of: backup) }
    }

    @Test("Files outside EFI/OC must stay as they are")
    func outside() async throws {
        try mac.sh("mmd -i \"$DEVICE\" ::/EFI/BOOT; echo boot > b; mcopy -i \"$DEVICE\" b ::/EFI/BOOT/BOOTx64.efi")
        try mac.putInSource(["config.plist": "new"])
        #expect(try await apply([change("config.plist", .add)]) == ["EFI/BOOT/BOOTx64.efi=boot", "EFI/OC/config.plist=new"])
        // An mcopy that also damages another file.
        try mac.fake("mcopy", "/usr/bin/mcopy \"$@\" || exit; case \"$*\" in *' ::/') /usr/bin/mdel -i \"$5\" ::/EFI/BOOT/BOOTx64.efi ;; esac")
        let backup = try await mac.backup()
        try await mac.images.makeWorkingCopy(of: backup)
        await #expect(throws: ApplyFailure.other("EFI/BOOT/BOOTx64.efi was changed by mistake.")) {
            try await mac.images.apply([change("config.plist", .add)], from: mac.source, config: try await mac.sourceConfig(), toWorkingCopyOf: backup)
        }
    }
}

@Suite("T4.10 Putting EFI/OC of a backup into an image", .enabled(if: StandIns.isSupported))
struct ReplaceOpenCoreTests {
    let mac: StandIns
    init() throws { mac = try StandIns() }

    /// Two backups with different files; returns the working copy of the second with EFI/OC of the first.
    private func replace(old: [String: String], new: [String: String]) async throws -> Backup {
        try mac.sh("mmd -i \"$DEVICE\" ::/EFI/BOOT; echo 1 > b; mcopy -i \"$DEVICE\" b ::/EFI/BOOT/BOOTx64.efi")
        if !old.isEmpty { try mac.putOnEFI(old) }
        let backup = try await mac.backup()
        try mac.sh("mdeltree -i \"$DEVICE\" ::/EFI/OC 2>/dev/null || true; echo 2 > b; mcopy -o -i \"$DEVICE\" b ::/EFI/BOOT/BOOTx64.efi")
        if !new.isEmpty { try mac.putOnEFI(new) }
        let current = try await mac.backup()
        try await mac.images.makeWorkingCopy(of: current)
        try await mac.images.replaceOpenCore(inWorkingCopyOf: current, with: backup, config: nil)
        #expect(try await mac.images.contents(of: .workingCopy(current)) == mac.images.contents(of: .original(backup)))
        #expect(try await mac.images.fileSystemError(in: .workingCopy(current)) == nil)
        #expect(await mac.store.digest(of: current) == current.digest, "the backups themselves never change")
        #expect(await mac.store.digest(of: backup) == backup.digest)
        return current
    }

    @Test("EFI/OC is exactly the one of the backup, and everything else stays")
    func replaces() async throws {
        let current = try await replace(
            old: ["config.plist": "old", "Kexts/A.kext/Contents/Info.plist": "a", "ACPI/Tiếng Việt [1].aml": "b", "Drivers/Empty.efi": "", ".hidden": "h"],
            new: ["config.plist": "new", "Kexts/B.kext/Contents/Info.plist": "b", "Resources/a.png": "a"]
        )
        #expect(try mac.list(.workingCopy(current)) == [
            "EFI/BOOT/BOOTx64.efi=2", "EFI/OC/.hidden=h", "EFI/OC/ACPI/Tiếng Việt [1].aml=b", "EFI/OC/Drivers/Empty.efi=", "EFI/OC/Kexts/A.kext/Contents/Info.plist=a", "EFI/OC/config.plist=old",
        ])
    }

    @Test("Also when there is no EFI/OC any more")
    func missing() async throws {
        let current = try await replace(old: ["config.plist": "old"], new: [:])
        #expect(try mac.list(.workingCopy(current)) == ["EFI/BOOT/BOOTx64.efi=2", "EFI/OC/config.plist=old"])
    }

    @Test("When there is no room for it, it says how much is needed and free")
    func full() async throws {
        try mac.sh("mkdir -p new/EFI/OC; head -c 5000000 /dev/zero > new/EFI/OC/big; mcopy -s -Q -i \"$DEVICE\" new/EFI ::/")
        let backup = try await mac.backup()
        try mac.sh("mdeltree -i \"$DEVICE\" ::/EFI/OC; head -c 6000000 /dev/zero > other; mcopy -i \"$DEVICE\" other ::/other")
        let current = try await mac.backup()
        try await mac.images.makeWorkingCopy(of: current)
        await #expect { try await mac.images.replaceOpenCore(inWorkingCopyOf: current, with: backup, config: nil) } throws: { error in
            guard case .full(let needed, let available)? = error as? ApplyFailure else { return false }
            return needed > 5_000_000 && needed < 5_100_000 && available > 2_000_000 && available < 2_400_000
        }
    }

    @Test("Files outside EFI/OC must stay as they are")
    func outside() async throws {
        try mac.fake("mcopy", "/usr/bin/mcopy \"$@\" || exit; case \"$*\" in *' ::/') /usr/bin/mdel -i \"$5\" ::/EFI/BOOT/BOOTx64.efi ;; esac")
        await #expect(throws: ApplyFailure.other("EFI/BOOT/BOOTx64.efi was changed by mistake.")) { try await replace(old: ["config.plist": "old"], new: ["config.plist": "new"]) }
    }
}

@Suite("T3.7 Checking an image", .enabled(if: StandIns.isSupported))
struct ImageCheckTests {
    let mac: StandIns
    init() throws { mac = try StandIns() }

    @Test("A damaged file system is found and described")
    func fileSystem() async throws {
        try mac.sh("head -c 3000000 /dev/zero > z; mcopy -i \"$DEVICE\" z ::/z")
        #expect(try await mac.images.fileSystemError(in: .original(try await mac.backup())) == nil)
        // Cut the chain of the file in the first FAT only.
        try mac.sh("printf '\\377\\377\\377' | dd of=\"$DEVICE\" bs=1 seek=2600 conv=notrunc 2>/dev/null")
        let error = try await mac.images.fileSystemError(in: .original(try await mac.backup()))
        #expect(error?.isEmpty == false)
        #expect(error?.contains("\n") == false)
    }

    @Test("Finds broken plists and files that were cut off")
    func damaged() async throws {
        let mach = FileSamples.machO, efi = FileSamples.efi, aml = FileSamples.aml
        try write([
            "Kexts/Good.kext/Contents/Info.plist": Data(configPlist().utf8), "Kexts/Good.kext/Contents/MacOS/Good": mach,
            "Kexts/Bad.kext/Contents/Info.plist": Data("<plist><dict>".utf8), "Kexts/Bad.kext/Contents/MacOS/Bad": mach.dropLast(100),
            "Drivers/Good.efi": efi, "Drivers/Bad.efi": efi.dropLast(10), "ACPI/Good.aml": aml, "ACPI/Bad.aml": aml.dropLast(1),
            "config.plist": Data("x".utf8), "Drivers/Empty.efi": Data(), "Resources/x.plist": Data("x".utf8), "Drivers/._Bad.efi": Data("x".utf8),
        ])
        let found = try await mac.images.damagedFiles(in: .original(try await mac.backup()))
        #expect(found == ["ACPI/Bad.aml", "config.plist", "Drivers/Bad.efi", "Kexts/Bad.kext/Contents/Info.plist", "Kexts/Bad.kext/Contents/MacOS/Bad"].map(EFIPath.init))
    }

    private func write(_ files: [String: Data]) throws {
        for (path, data) in files {
            let file = mac.folder.appending(path: "new/EFI/OC/\(path)")
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: file)
        }
        try mac.sh("mcopy -s -Q -i \"$DEVICE\" new/EFI ::/")
    }
}

/// The smallest files that have the structure of real ones.
enum FileSamples {
    static func number(_ value: Int, bytes: Int, bigEndian: Bool = false) -> Data {
        let little = (0..<bytes).map { UInt8(value >> ($0 * 8) & 0xff) }
        return Data(bigEndian ? little.reversed() : little)
    }

    /// Header, one 64-bit segment and one symbol table at the end.
    static let machO: Data = {
        let header = [0xfeedfacf, 0x01000007, 3, 11, 2, 72 + 24, 0, 0].map { number($0, bytes: 4) }.reduce(Data(), +)
        let segment = number(0x19, bytes: 4) + number(72, bytes: 4) + Data(count: 16) + [0, 4096, 0, 400].map { number($0, bytes: 8) }.reduce(Data(), +) + Data(count: 16)
        let symbols = [2, 24, 400, 3, 448, 52].map { number($0, bytes: 4) }.reduce(Data(), +)
        let start = header + segment + symbols
        return start + Data(count: 500 - start.count)
    }()

    static let fatMachO = fat([(0x01000007, machO)])

    static func fat(_ parts: [(kind: Int, data: Data)]) -> Data {
        var header = [0xcafebabe, parts.count], offset = 64
        for part in parts {
            header += [part.kind, 3, offset, part.data.count, 0]
            offset += part.data.count
        }
        let start = header.map { number($0, bytes: 4, bigEndian: true) }.reduce(Data(), +)
        return parts.reduce(start + Data(count: 64 - start.count)) { $0 + $1.data }
    }

    /// DOS header, PE header and one section.
    static let efi: Data = {
        let dos = Data("MZ".utf8) + Data(count: 58) + number(64, bytes: 4)
        let coff = Data("PE\0\0".utf8) + number(0x8664, bytes: 2) + number(1, bytes: 2) + Data(count: 12) + number(16, bytes: 2) + Data(count: 2)
        let section = Data(count: 16) + number(100, bytes: 4) + number(200, bytes: 4) + Data(count: 16)
        let start = dos + coff + Data(count: 16) + section
        return start + Data(count: 300 - start.count)
    }()

    static let aml = Data("SSDT".utf8) + number(60, bytes: 4) + Data(count: 52)
}

@Suite("T3.7 Files that were cut off")
struct FileFormatTests {
    @Test("Complete files are fine")
    func complete() {
        #expect(!FileFormat.machO.isDamaged(FileSamples.machO))
        #expect(!FileFormat.machO.isDamaged(FileSamples.fatMachO))
        #expect(!FileFormat.efi.isDamaged(FileSamples.efi))
        #expect(!FileFormat.aml.isDamaged(FileSamples.aml))
        #expect(!FileFormat.plist.isDamaged(Data(configPlist().utf8)))
    }

    @Test("Cut off anywhere, even inside the header", arguments: [1, 3, 8, 30, 60, 65, 100, 130, 200, 299])
    func cutOff(length: Int) {
        #expect(FileFormat.machO.isDamaged(FileSamples.machO.prefix(length)))
        #expect(FileFormat.machO.isDamaged(FileSamples.fatMachO.prefix(length)))
        #expect(FileFormat.efi.isDamaged(FileSamples.efi.prefix(length)))
        if length < 60 { #expect(FileFormat.aml.isDamaged(FileSamples.aml.prefix(length))) }
        if length < 300 { #expect(FileFormat.plist.isDamaged(Data(configPlist().utf8).prefix(length))) }
    }

    @Test("Old kexts also hold a program for PowerPC, which no Mac with OpenCore runs", arguments: [18, 0x01000012])
    func powerPC(kind: Int) {
        let old = Data([0xfe, 0xed, 0xfa, 0xce]) + Data(count: 96)
        #expect(!FileFormat.machO.isDamaged(FileSamples.fat([(kind, old), (0x01000007, FileSamples.machO)])))
        #expect(FileFormat.machO.isDamaged(FileSamples.fat([(kind, old), (0x01000007, FileSamples.machO)]).dropLast(1)))
        #expect(FileFormat.machO.isDamaged(FileSamples.fat([(kind, old), (0x01000007, Data(count: 500))])), "the program for Intel is still checked")
        #expect(FileFormat.machO.isDamaged(FileSamples.fat([(kind, old)])), "nothing that this Mac could run")
    }

    @Test("Filled with zeros, as after a write that never reached the disk")
    func zeros() {
        for format in [FileFormat.machO, .efi, .aml, .plist] { #expect(format.isDamaged(Data(count: 1000))) }
    }

    @Test("Nonsense sizes are damage, not a crash")
    func nonsense() {
        var mach = FileSamples.machO, efi = FileSamples.efi
        mach.replaceSubrange(72..<88, with: Data(repeating: 0xff, count: 16))
        efi.replaceSubrange(60..<64, with: Data(repeating: 0xff, count: 4))
        #expect(FileFormat.machO.isDamaged(mach))
        #expect(FileFormat.efi.isDamaged(efi))
    }

    @Test("The format follows from the place and the name", arguments: [
        ("Kexts/A.kext/Contents/MacOS/A", FileFormat.machO), ("Kexts/A.kext/Contents/Info.plist", .plist), ("config.plist", .plist),
        ("Drivers/HfsPlus.EFI", .efi), ("ACPI/SSDT-1.aml", .aml), ("Resources/x.plist", nil), ("Kexts/A.kext/Contents/Resources/a.txt", nil),
    ])
    func formats(path: String, format: FileFormat?) {
        #expect(FileFormat(of: EFIPath(path)) == format)
    }
}
