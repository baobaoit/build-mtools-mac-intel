import BaoEFIApplication
import BaoEFIDomain
@testable import BaoEFIInfrastructure
import Foundation
import Testing

/// Answers downloads with files of `downloads/`, named like the last part of the address.
private func serveDownloads(_ mac: StandIns) throws {
    try mac.sh("mkdir -p downloads")
    try mac.fake("curl", """
        out=; url=; while [ $# -gt 0 ]; do case "$1" in -o) out=$2; shift ;; http*) url=$1 ;; esac; shift; done
        echo "$url" >> '\(mac.folder.path)/requests'
        [ ! -e '\(mac.folder.path)/offline' ] || exit 6
        file='\(mac.folder.path)/downloads/'$(basename "${url%%\\?*}"); [ -e "$file" ] || { echo 'curl: (22) error: 404' >&2; exit 22; }
        cp "$file" "$out"
        """)
}

private let v108 = OpenCoreVersion("1.0.8")!, v109 = OpenCoreVersion("1.0.9")!, v110 = OpenCoreVersion("1.1.0")!

/// Puts a release into `downloads/` with an ocvalidate that finds as many problems as config.plist has lines with "wrong".
/// It repeats what comes after the line "say" in config.plist.
/// Up to 0.8.0 it names its version only if it cannot read a file.
private func release(_ mac: StandIns, _ version: String, validatorVersion: String? = nil, type: String = "RELEASE") throws {
    let alwaysNamesVersion = try #require(OpenCoreVersion(version)) > OpenCoreVersion("0.8.0")!
    try mac.sh("""
        rm -rf z; mkdir -p z/Utilities/ocvalidate z/X64/EFI/OC/Drivers
        cat > z/Utilities/ocvalidate/ocvalidate <<'X'
        #!/bin/bash
        [ -f "$1" ] && ! \(alwaysNamesVersion) || printf '\\nNOTE: This version of ocvalidate is only compatible with OpenCore version \(validatorVersion ?? version)!\\n\\n'
        [ -f "$1" ] || { echo "Failed to read $1"; exit 255; }
        if grep -q odd "$1"; then exit 0; fi
        if grep -qx say "$1"; then sed 1d "$1"; printf 'Serialisation returns 1 error!\\n\\n\\nCompleted validating %s in 2 ms. Found 1 issue requiring attention.\\n' "$1"; exit 1; fi
        n=$(grep -c wrong "$1"); [ "$n" != 0 ] || { echo "Completed validating $1 in 2 ms. No issues found."; exit 0; }
        printf 'OCS: No schema for Foo at 2 index, context <Add>!\\nSerialisation returns 1 error!\\n\\nKernel->Add[1]->BundlePath is wrong!\\nCheckKernel returns 1 error!\\n\\nCompleted validating %s in 2 ms. Found 2 issues requiring attention.\\n' "$1"; exit 1
        X
        cp z/Utilities/ocvalidate/ocvalidate z/Utilities/ocvalidate/ocvalidate.linux
        printf 'core \(version) \(type)' > z/X64/EFI/OC/OpenCore.efi; printf 'runtime \(version)' > z/X64/EFI/OC/Drivers/OpenRuntime.efi
        printf 'canopy \(version) \(type)' > z/X64/EFI/OC/Drivers/OpenCanopy.efi; echo x > z/X64/EFI/OC/Drivers/Notes.txt
        cd z; rm -f ../downloads/OpenCore-\(version)-\(type).zip; zip -qr ../downloads/OpenCore-\(version)-\(type).zip .
        """)
}

@Suite("T4.13 Downloads that do not move", .enabled(if: StandIns.isSupported))
struct DownloadLimitTests {
    let mac: StandIns
    init() throws { mac = try StandIns() }

    /// A curl that writes down its arguments and ends each time with the next of these codes.
    private func download(_ exitCodes: [Int]) async throws -> (failure: DownloadFailure?, calls: [String]) {
        try mac.sh("rm -f calls")
        try mac.fake("curl", """
            echo "$*" >> '\(mac.folder.path)/calls'; codes=(\(exitCodes.map(String.init).joined(separator: " ")))
            exit "${codes[$(wc -l < '\(mac.folder.path)/calls') - 1]}"
            """)
        var failure: DownloadFailure?
        do throws(DownloadFailure) { try await ReleaseDownload(tools: mac.tools).file("https://example.com/a", to: mac.folder.appending(path: "a")) } catch { failure = error }
        return (failure, try mac.sh("cat calls").split(separator: "\n").map(String.init))
    }

    @Test("Stops when there is no connection within 20 seconds, no progress for 30, or no end after 5 minutes")
    func limits() async throws {
        let (failure, calls) = try await download([0])
        #expect(failure == nil)
        #expect(calls == ["-sSfL --connect-timeout 20 --speed-limit 1000 --speed-time 30 --max-time 300 -o \(mac.folder.path)/a https://example.com/a"])
    }

    @Test("Tries once more by itself", arguments: [28, 18, 56])
    func again(code: Int) async throws {
        let (failure, calls) = try await download([code, 0])
        #expect(failure == nil)
        #expect(calls.count == 2)
    }

    @Test("Gives up after the second time", arguments: [(28, DownloadFailure.tooSlow), (6, .offline), (56, .offline)])
    func givesUp(code: Int, expected: DownloadFailure) async throws {
        let (failure, calls) = try await download([code, code, 0])
        #expect(failure == expected)
        #expect(calls.count == 2)
    }

    @Test("Does not ask again when the server has answered")
    func answered() async throws {
        #expect(try await download([22, 0]).calls.count == 1)
    }
}

@Suite("T3.8 Known OpenCore releases")
struct KnownReleasesTests {
    let releases = ReleaseCatalog.known.releases

    @Test("Every release since 0.6.7, as RELEASE and DEBUG")
    func complete() {
        #expect(releases.count == 86)
        #expect(Set(releases.map(\.build)).count == 86)
        #expect(releases.map(\.build.version).min()?.description == "0.6.7")
        #expect(ReleaseCatalog.known.newestVersion == v109)
    }

    @Test("Every digest is a real one, and OpenCore.efi differs in each release")
    func digests() {
        #expect(Set(releases.map(\.openCore)).count == 86)
        for digest in releases.flatMap({ [$0.openCore, $0.openRuntime] }) {
            #expect(digest.description.count == 64)
            #expect(digest.description.allSatisfy { $0.isHexDigit })
            #expect(digest != .emptyFile)
        }
    }

    @Test("T10.7 OpenCore.efi of 1.0.9", arguments: [
        (OpenCoreBuild.BuildType.release, "504ebfd4052cbfa7c9737dfabb4a6b89dbc70331c0322b1adda6c4bd61bcb44d"), (.debug, "5d46d70b99da495ea8caee2aad7546ea60516ad6d3fa29d5d9007e58f15abb5d"),
    ])
    func newest(type: OpenCoreBuild.BuildType, digest: String) {
        #expect(ReleaseCatalog.known.identify(FileDigest(digest)) == .identified(OpenCoreBuild(version: v109, type: type)))
    }

    @Test("T10.7 Every driver is known since 1.0.0, and none before")
    func drivers() throws {
        let v100 = try #require(OpenCoreVersion("1.0.0"))
        let counts = ["1.0.0": 34, "1.0.1": 34, "1.0.2": 34, "1.0.3": 45, "1.0.4": 45, "1.0.5": 52, "1.0.6": 52, "1.0.7": 52, "1.0.8": 52, "1.0.9": 52]
        for release in releases {
            #expect(release.drivers?.count == (release.build.version < v100 ? nil : counts["\(release.build.version)"]), "\(release.build)")
        }
        let all = releases.compactMap(\.drivers)
        #expect(all.map(\.count).reduce(0, +) == 904)
        for (name, digest) in all.joined() {
            #expect(name.components.count == 1 && name.name.hasSuffix(".efi"))
            #expect(digest.description.count == 64 && digest.description.allSatisfy(\.isHexDigit) && digest != .emptyFile)
        }
    }

    @Test("T10.7 OpenRuntime.efi is the same in both tables")
    func sameRuntime() {
        let both = releases.filter { $0.drivers != nil }
        #expect(both.count == 20)
        for release in both { #expect(release.drivers?[EFIPath("OpenRuntime.efi")] == release.openRuntime, "\(release.build)") }
    }
}

/// Downloads a release with the script that made the tables.
@Suite("T10.7 The tables of known releases", .enabled(if: ProcessInfo.processInfo.environment["BAOEFI_LIVE_TESTS"] == "1"))
struct LiveKnownReleasesTests {
    @Test("Each line for 1.0.9 is in them")
    func newest() throws {
        let lines = try StandIns.shell("'\(StandIns.repository.path)/scripts/known-releases.sh' 1.0.9").split(separator: "\n").map { $0.split(separator: " ").map(String.init) }.filter { $0.count == 4 }
        #expect(lines.count == 2 + 2 * 52)
        for line in lines {
            let release = try #require(ReleaseCatalog.known.releases.first { "\($0.build.version)" == line[0] && $0.build.type.rawValue.uppercased() == line[1] })
            if line[2].hasSuffix(".efi") {
                #expect(release.drivers?[EFIPath(line[2])] == FileDigest(line[3]), "\(line[2])")
            } else {
                #expect([release.openCore, release.openRuntime] == [FileDigest(line[2]), FileDigest(line[3])])
            }
        }
    }
}

@Suite("T3.10 Looking for new releases", .enabled(if: StandIns.isSupported))
struct ReleaseUpdateTests {
    let mac: StandIns
    var source: GitHubReleases { GitHubReleases(tools: mac.tools, folders: mac.folders) }

    init() throws {
        mac = try StandIns()
        try serveDownloads(mac)
        for type in ["RELEASE", "DEBUG"] { try release(mac, "1.1.0", type: type) }
        try mac.put(#"[{"tag_name":"1.1.0"},{"tag_name":"1.0.9"},{"tag_name":"beta"},{"tag_name":"0.5.0"}]"#, at: "downloads/releases")
    }

    @Test("Learns a new release and remembers it")
    func learns() async throws {
        #expect(try await source.catalog() == .known)
        let updated = try await source.update()
        #expect(updated.releases.count == 88)
        #expect(updated.newestVersion == v110)
        let core = FileDigest(try mac.sh("printf 'core 1.1.0 DEBUG' | sha256sum").prefix(64).description)
        #expect(updated.identify(core) == .identified(OpenCoreBuild(version: v110, type: .debug)))
        #expect(try await source.catalog() == updated)
        try mac.sh("rm requests")
        #expect(try await source.update() == updated)
        #expect(try mac.sh("cat requests").split(separator: "\n").count == 1, "nothing is downloaded twice")
    }

    @Test("When offline, or when a release is incomplete, nothing is learned", arguments: ["touch offline", "rm downloads/OpenCore-1.1.0-DEBUG.zip", "echo x > downloads/OpenCore-1.1.0-RELEASE.zip", "echo x > downloads/releases"])
    func fails(problem: String) async throws {
        try mac.sh(problem)
        do {
            _ = try await source.update()
            Issue.record("must fail")
        } catch {
            #expect((error == .offline) == problem.contains("offline"))
        }
        #expect(try await source.catalog() == .known)
    }

    @Test("T10.8 Learns every driver, also for the next start")
    func drivers() async throws {
        let updated = try await source.update()
        for type in [OpenCoreBuild.BuildType.release, .debug] {
            func digest(_ text: String) throws -> FileDigest { FileDigest(try mac.sh("printf '\(text)' | sha256sum").prefix(64).description) }
            let expected = [EFIPath("OpenRuntime.efi"): try digest("runtime 1.1.0"), EFIPath("OpenCanopy.efi"): try digest("canopy 1.1.0 \(type.rawValue.uppercased())")]
            for catalog in [updated, try await source.catalog()] {
                #expect(catalog.releases.first { $0.build == OpenCoreBuild(version: v110, type: type) }?.drivers == expected)
            }
        }
    }

    @Test("T10.8 A release that an older app has learned, without drivers, is learned again")
    func oldFile() async throws {
        let old = #"{"version":"1.1.0","type":"release","openCore":"a","openRuntime":"b"}"#
        try mac.put("[\(old)]", at: "Application Support/releases.json")
        #expect(try await source.catalog() == .known)
        let updated = try await source.update()
        #expect(updated.releases.count == 88)
        #expect(updated.releases.filter { $0.build.version == v110 && $0.drivers?.count == 2 }.count == 2)
        #expect(try await source.catalog() == updated)
    }

    @Test("T10.8 Without OpenRuntime.efi, nothing is learned")
    func noRuntime() async throws {
        try mac.sh("zip -qd downloads/OpenCore-1.1.0-RELEASE.zip X64/EFI/OC/Drivers/OpenRuntime.efi")
        await #expect(throws: ReleaseDownload.damaged) { try await source.update() }
        #expect(try await source.catalog() == .known)
    }

    @Test("A broken file with learned releases does no harm")
    func broken() async throws {
        try mac.put("broken", at: "Application Support/releases.json")
        #expect(try await source.catalog() == .known)
    }
}

@Suite("T3.10, T3.11 ocvalidate", .enabled(if: StandIns.isSupported))
struct OCValidateTests {
    let mac: StandIns
    var validator: OCValidate { OCValidate(tools: mac.tools, folders: mac.folders) }

    init() throws {
        mac = try StandIns()
        try serveDownloads(mac)
        try release(mac, "1.0.8")
    }

    private func validate(_ config: String, version: OpenCoreVersion = v108) async throws -> [ConfigFinding] {
        try mac.putOnEFI(["config.plist": config])
        try await validator.install(for: version)
        return try await validator.validateConfig(in: .original(try await mac.backup()), version: version)
    }

    @Test("Downloads the release once and keeps ocvalidate")
    func install() async throws {
        #expect(await !validator.isInstalled(for: v108))
        try await validator.install(for: v108)
        #expect(await validator.isInstalled(for: v108))
        #expect(await !validator.isInstalled(for: v109))
        #expect(try mac.sh("cat requests") == "https://github.com/acidanthera/OpenCorePkg/releases/download/1.0.8/OpenCore-1.0.8-RELEASE.zip\n")
    }

    @Test("A failed download leaves nothing behind and does not touch other versions", arguments: [
        ("touch offline", DownloadFailure.offline), ("rm downloads/*", .other("The server answered: 404")), ("truncate -s 300 downloads/*", .other("The download is damaged or incomplete.")),
    ])
    func failure(problem: String, failure: DownloadFailure) async throws {
        try await validator.install(for: v108)
        try release(mac, "1.0.9")
        try mac.sh(problem)
        do {
            try await validator.install(for: v109)
            Issue.record("must fail")
        } catch {
            #expect(error == failure)
        }
        #expect(await !validator.isInstalled(for: v109))
        #expect(await validator.isInstalled(for: v108))
    }

    @Test("An ocvalidate of another version is refused")
    func wrongVersion() async throws {
        try release(mac, "1.0.9", validatorVersion: "1.0.8")
        await #expect(throws: DownloadFailure.wrongVersion) { try await validator.install(for: v109) }
        #expect(await !validator.isInstalled(for: v109))
    }

    @Test("No messages for a good config.plist")
    func good() async throws {
        #expect(try await validate("good") == [])
    }

    @Test("Only what is wrong with settings is returned")
    func bad() async throws {
        #expect(try await validate("wrong") == [.unusedKey("Foo", in: "Add"), .other("Kernel->Add[1]->BundlePath is wrong!")])
    }

    /// What ocvalidate 1.0.8 says about such files. The values are made up.
    @Test("A serial number that ocvalidate repeats is hidden (AT-21)", arguments: [
        ("OCS: Failed to parse data field as value with type mdata and <3q2+7wECAwQ=> contents, context <ROM>!\n",
         ["OCS: Failed to parse data field as value with type mdata and <hidden> contents, context <ROM>!"]),
        ("OCS: Failed to calculate size of data field containing <TUFERVVQ> as type integer, context <MLB>!\n",
         ["OCS: Failed to calculate size of data field containing <hidden> as type integer, context <MLB>!"]),
        ("OCS: Failed to calculate size of data field containing <TUFERVVQ\n\t\t\tTUFERQ==> as type integer, context <SystemUUID>!\n",
         ["OCS: Failed to calculate size of data field containing <hidden> as type integer, context <SystemUUID>!"]),
        ("OCS: Failed to parse data field as blob with type string and <TUFERVVQ> contents, context <BoardSerialNumber>!\n",
         ["OCS: Failed to parse data field as blob with type string and <hidden> contents, context <BoardSerialNumber>!"]),
        // It stops after 255 characters, without a line break, so nobody can tell which setting this was.
        ("OCS: Failed to calculate size of data field containing <\(String(repeating: "TUFERVVQ", count: 25))",
         ["OCS: Failed to calculate size of data field containing <hidden>"]),
        ("OCS: Failed to calculate size of data field containing <TUFERVVQ> as type integer, context <MLOCS: No schema for Foo at 2 index, context <Add>!\n",
         ["OCS: Failed to calculate size of data field containing <hidden>", "OCS: No schema for Foo at 2 index, context <Add>!"]),
        ("OCS: Failed to parse string field as value with type integer and <5> contents, context <Timeout>!\n"
            + "OCS: Failed to calculate size of data field containing <TUFERVVQ> as type integer, context <SystemSerialNumber>!\n",
         ["OCS: Failed to parse string field as value with type integer and <5> contents, context <Timeout>!",
          "OCS: Failed to calculate size of data field containing <hidden> as type integer, context <SystemSerialNumber>!"]),
    ])
    func hidden(says: String, messages: [String]) async throws {
        #expect(try await validate("say\n" + says) == messages.map(OCValidate.finding))
    }

    @Test("An answer it cannot understand is an error, never a pass", arguments: ["1.0.8", "0.8.0"])
    func odd(version: String) async throws {
        try release(mac, version)
        await #expect(throws: (any Error).self) { try await validate("odd", version: #require(OpenCoreVersion(version))) }
    }

    @Test("Releases up to 0.8.0 do not name their version when they check a file", arguments: [
        ("good", []), ("wrong", ["OCS: No schema for Foo at 2 index, context <Add>!", "Kernel->Add[1]->BundlePath is wrong!"]),
    ])
    func old(config: String, messages: [String]) async throws {
        try release(mac, "0.8.0")
        #expect(try await validate(config, version: #require(OpenCoreVersion("0.8.0"))) == messages.map(OCValidate.finding))
    }

    @Test("An ocvalidate that was exchanged for one of another version is an error")
    func exchanged() async throws {
        try release(mac, "1.0.9")
        try await validator.install(for: v109)
        #expect(try await validate("good") == [])
        try mac.sh("cp '\(mac.folders.validator(v109).path)' '\(mac.folders.validator(v108).path)'")
        let backup = try await mac.backup()
        await #expect(throws: (any Error).self) { try await validator.validateConfig(in: .original(backup), version: v108) }
    }

    @Test("Without config.plist or without ocvalidate it is an error")
    func missing() async throws {
        let backup = try await mac.backup()
        await #expect(throws: (any Error).self) { try await validator.validateConfig(in: .original(backup), version: v108) }
        try await validator.install(for: v108)
        await #expect(throws: (any Error).self) { try await validator.validateConfig(in: .original(backup), version: v108) }
    }
}

@Suite("T9.3 What ocvalidate means")
struct ConfigFindingMessageTests {
    @Test("Missing and unused keys are recognized", arguments: [
        ("OCS: Missing key HideVerbose, context <Drivers>!", ConfigFinding.missingKey("HideVerbose", in: "Drivers")),
        ("OCS: Missing key NVRAM, context <root>!", .missingKey("NVRAM", in: "root")),
        ("OCS: No schema for DeviceColors at 1 index, context <Generic>!", .unusedKey("DeviceColors", in: "Generic")),
        ("OCS: No schema for #My own key, old at 12 index, context <root>!", .unusedKey("#My own key, old", in: "root")),
    ])
    func recognized(message: String, finding: ConfigFinding) {
        #expect(OCValidate.finding(in: message) == finding)
    }

    @Test("Anything else stays as it is", arguments: [
        "OCS: Missing key Foo, context <Gen", "OCS: Missing key Foo, context <MLOCS: Missing key Bar, context <Generic>!",
        "OCS: No type match for Target at 3 index, expected type integer got string, context <Debug>!", "OCS: No serialized key at 2 index, context <Generic>!",
        "OCS: Failed to parse data field as value with type mdata and <hidden> contents, context <ROM>!",
        "Kernel->Add[1]->BundlePath is wrong!", "",
    ])
    func other(message: String) {
        #expect(OCValidate.finding(in: message) == .other(message))
    }
}

/// These use the internet and the real ocvalidate.
@Suite("T3.11 Real ocvalidate", .enabled(if: ProcessInfo.processInfo.environment["BAOEFI_LIVE_TESTS"] == "1"))
struct LiveOCValidateTests {
    @Test("The official sample passes, and a mistake in it is named", arguments: ["1.0.8", "0.8.1", "0.8.0", "0.6.9"])
    func sample(release: String) async throws {
        let version = try #require(OpenCoreVersion(release))
        let folder = FileManager.default.temporaryDirectory.appending(path: "BaoEFI-live-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let folders = AppFolders(root: folder)
        let validator = OCValidate(tools: Toolbox(efiSafe: "", path: ProcessInfo.processInfo.environment["PATH"] ?? ""), folders: folders)
        try await validator.install(for: version)
        try StandIns.shell("cd '\(folder.path)'; curl -sfLO https://github.com/acidanthera/OpenCorePkg/releases/download/\(release)/OpenCore-\(release)-RELEASE.zip; unzip -qj *.zip Docs/Sample.plist; sed 's#<string>VirtualSMC.kext</string>#<string></string>#' Sample.plist > Bad.plist")
        #expect(try await validator.validate(folder.appending(path: "Sample.plist"), version: version) == [])
        #expect(try await validator.validate(folder.appending(path: "Bad.plist"), version: version) == ["Kernel->Add[1]->BundlePath does NOT contain .kext suffix!"])
        // The made-up values stand where they have the wrong kind or the wrong length.
        try StandIns.shell("""
            cd '\(folder.path)'; sed -e 's#<data>ESIzRFVm</data>#<data>3q2+7wECAwQ=</data>#' -e 's#<string>M0000000000000001</string>#<data>TUFERVVQ</data>#' \\
            -e 's#<string>W00000000001</string>#<data>TUFE\\nRVVQ</data>#' Sample.plist > Serials.plist
            """)
        let messages = try await validator.validate(folder.appending(path: "Serials.plist"), version: version)
        #expect(messages.count == 3)
        for key in ["ROM", "MLB", "SystemSerialNumber"] { #expect(messages.contains { $0.contains("<hidden>") && $0.hasSuffix("context <\(key)>!") }, "\(key)") }
        for secret in ["3q2", "TUFE", "RVVQ"] { #expect(!messages.joined().contains(secret), "\(secret)") }

        let config = try FolderReader.declarations(in: Data(contentsOf: folder.appending(path: "Sample.plist")))
        #expect(config.kexts.contains { $0.bundle == EFIPath("Lilu.kext") })
        #expect(config.drivers.contains { $0.path == EFIPath("OpenRuntime.efi") })
    }

    @Test("T9.3 The sample of another version: every key is named, and the XML of the app corrects it")
    func otherVersion() async throws {
        let v107 = try #require(OpenCoreVersion("1.0.7"))
        let folder = FileManager.default.temporaryDirectory.appending(path: "BaoEFI-live-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let validator = OCValidate(tools: Toolbox(efiSafe: "", path: ProcessInfo.processInfo.environment["PATH"] ?? ""), folders: AppFolders(root: folder))
        for version in [v107, v108] {
            try await validator.install(for: version)
            try StandIns.shell("cd '\(folder.path)'; curl -sfLO https://github.com/acidanthera/OpenCorePkg/releases/download/\(version)/OpenCore-\(version)-RELEASE.zip; unzip -qp *-\(version)-*.zip Docs/Sample.plist > \(version).plist")
        }
        func findings(_ file: String, _ version: OpenCoreVersion) async throws -> [ConfigFinding] {
            try await validator.validate(folder.appending(path: file), version: version).map(OCValidate.finding)
        }
        let missing = try await findings("1.0.7.plist", v108)
        #expect(missing == Array(repeating: .missingKey("HideVerbose", in: "Drivers"), count: 50))
        #expect(try await findings("1.0.8.plist", v107) == Array(repeating: .unusedKey("HideVerbose", in: "Drivers"), count: 50))

        let old = try String(contentsOf: folder.appending(path: "1.0.7.plist"), encoding: .utf8)
        let config = try FolderReader.declarations(in: Data(old.utf8))
        guard case .missingKeys(let keys, _)? = missing.problems(openCore: v108, config: config).first else { Issue.record("no missing keys"); return }
        #expect(keys.first?.drivers.count == 50)
        let xml = try #require(keys.first?.xml), load = "<key>LoadEarly</key>", start = try #require(old.range(of: "<key>Drivers</key>"))
        let corrected = old[..<start.lowerBound] + old[start.lowerBound...].replacing(load, with: xml + load)
        try String(corrected).write(to: folder.appending(path: "New.plist"), atomically: true, encoding: .utf8)
        #expect(try await findings("New.plist", v108) == [])
    }
}
