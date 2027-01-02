import BaoEFIApplication
import BaoEFIDomain
import Foundation

/// Downloads official OpenCore releases.
struct ReleaseDownload: Sendable {
    let tools: Toolbox

    static let damaged = DownloadFailure.other("The download is damaged or incomplete.")

    /// The largest file, a release, has 10 MB.
    private static let longest = Duration.seconds(300)
    private static let limits = ["--connect-timeout", "20", "--speed-limit", "1000", "--speed-time", "30"]

    /// Tries twice, unless the server has answered that it does not have the file.
    func file(_ address: String, to file: URL) async throws(DownloadFailure) {
        let start = ContinuousClock.now
        do {
            try await attempt(address, to: file, within: Self.longest)
        } catch .offline, .tooSlow {
            let rest = Self.longest - (ContinuousClock.now - start)
            guard rest >= .seconds(1) else { throw .tooSlow }
            try await attempt(address, to: file, within: rest)
        }
    }

    private func attempt(_ address: String, to file: URL, within time: Duration) async throws(DownloadFailure) {
        let result: CommandResult
        do {
            result = try await tools.command("curl", ["-sSfL"] + Self.limits + ["--max-time", "\(time.components.seconds)", "-o", file.path, address]).run()
        } catch {
            throw .other("\(error)")
        }
        switch result.exitCode {
        case 0: return
        // No name, no connection, or it broke off.
        case 5, 6, 7, 18, 52, 55, 56: throw .offline
        case 28: throw .tooSlow
        case 22: throw .other("The server answered: \(result.errors.split(separator: " ").last.map { $0.trimmingCharacters(in: .newlines) } ?? "error")")
        default: throw .other(result.errors.trimmingCharacters(in: .newlines))
        }
    }

    /// Downloads a release and unpacks some of its files into a new folder.
    func release(_ version: OpenCoreVersion, _ type: OpenCoreBuild.BuildType, files: [String]) async throws(DownloadFailure) -> TemporaryFolder {
        guard let folder = try? TemporaryFolder() else { throw .other("There is no room for temporary files.") }
        let archive = folder.url.appending(path: "release.zip")
        try await file("https://github.com/acidanthera/OpenCorePkg/releases/download/\(version)/OpenCore-\(version)-\(type.rawValue.uppercased()).zip", to: archive)
        // unzip compares each file with its checksum.
        let result = try? await tools.command("unzip", ["-q", "-o", archive.path] + files + ["-d", folder.url.path]).run()
        guard result?.exitCode == 0 else { throw Self.damaged }
        return folder
    }
}

/// The known releases, and newer ones found on GitHub.
public struct GitHubReleases: ReleaseCatalogSource {
    private struct Entry: Decodable {
        let tag_name: String
    }

    private struct Learned: Codable {
        let version: String
        let type: String
        let openCore: String
        let openRuntime: String
        /// By file name. Without them, as an older app has written it, the whole file is broken.
        let drivers: [String: String]
    }

    private let tools: Toolbox
    private let folders: AppFolders

    public init(tools: Toolbox, folders: AppFolders) {
        self.tools = tools
        self.folders = folders
    }

    public func catalog() async throws -> ReleaseCatalog {
        // If the file is broken, its releases are simply learned again.
        guard let data = try? Data(contentsOf: folders.releases), let learned = try? JSONDecoder().decode([Learned].self, from: data) else { return .known }
        return ReleaseCatalog.known.adding(learned.compactMap { entry in
            guard let version = OpenCoreVersion(entry.version), let type = OpenCoreBuild.BuildType(rawValue: entry.type) else { return nil }
            return .init(
                version: version, type: type, openCore: FileDigest(entry.openCore), openRuntime: FileDigest(entry.openRuntime),
                drivers: Dictionary(entry.drivers.map { (EFIPath($0), FileDigest($1)) }) { $1 }
            )
        })
    }

    public func update() async throws(DownloadFailure) -> ReleaseCatalog {
        let known = (try? await catalog()) ?? .known
        var found: [ReleaseCatalog.Release] = []
        for version in try await publishedVersions() where !known.releases.contains(where: { $0.build.version == version }) {
            if let newest = ReleaseCatalog.known.newestVersion, version < newest { continue }
            for type in [OpenCoreBuild.BuildType.release, .debug] { found.append(try await inspect(version, type)) }
        }
        guard !found.isEmpty else { return known }

        let updated = known.adding(found)
        let learned = updated.releases.dropFirst(ReleaseCatalog.known.releases.count).map { release in
            Learned(
                version: "\(release.build.version)", type: release.build.type.rawValue, openCore: "\(release.openCore)", openRuntime: "\(release.openRuntime)",
                drivers: Dictionary(uniqueKeysWithValues: (release.drivers ?? [:]).map { ("\($0)", "\($1)") })
            )
        }
        do {
            try FileManager.default.createDirectory(at: folders.root, withIntermediateDirectories: true)
            try JSONEncoder().encode(learned).write(to: folders.releases, options: .atomic)
        } catch {
            throw .other("\(error)")
        }
        return updated
    }

    private func publishedVersions() async throws(DownloadFailure) -> [OpenCoreVersion] {
        guard let folder = try? TemporaryFolder() else { throw .other("There is no room for temporary files.") }
        let file = folder.url.appending(path: "releases.json")
        try await ReleaseDownload(tools: tools).file("https://api.github.com/repos/acidanthera/OpenCorePkg/releases?per_page=30", to: file)
        guard let data = try? Data(contentsOf: file), let entries = try? JSONDecoder().decode([Entry].self, from: data) else { throw ReleaseDownload.damaged }
        return entries.compactMap { OpenCoreVersion($0.tag_name) }.sorted()
    }

    private func inspect(_ version: OpenCoreVersion, _ type: OpenCoreBuild.BuildType) async throws(DownloadFailure) -> ReleaseCatalog.Release {
        let core = "X64/EFI/OC/OpenCore.efi", driverFolder = "X64/EFI/OC/Drivers"
        let folder = try await ReleaseDownload(tools: tools).release(version, type, files: [core, "\(driverFolder)/*.efi"])
        guard let openCore = await digest(ofFile: folder.url.appending(path: core)),
              let drivers = try? await FileListing(of: folder.url.appending(path: driverFolder)).digests(),
              let openRuntime = drivers.first(where: { $0.path == "OpenRuntime.efi" })?.digest else { throw ReleaseDownload.damaged }
        return .init(
            version: version, type: type, openCore: openCore, openRuntime: openRuntime, drivers: Dictionary(drivers.map { (EFIPath($0.path), $0.digest) }) { $1 }
        )
    }
}
