public struct OpenCoreBuild: Hashable, Sendable {
    public enum BuildType: String, Hashable, Sendable {
        case release, debug
    }

    public let version: OpenCoreVersion
    public let type: BuildType

    public init(version: OpenCoreVersion, type: BuildType) {
        self.version = version
        self.type = type
    }
}

public enum OpenCoreIdentification: Hashable, Sendable {
    case identified(OpenCoreBuild)
    /// There is an OpenCore.efi, but it is not an official release.
    case notRecognized
    case notInstalled
}

/// Official OpenCore releases, recognized by the digests of their files.
/// OpenCore.efi does not contain its version number in readable form.
public struct ReleaseCatalog: Hashable, Sendable {
    public struct Release: Hashable, Sendable {
        public let build: OpenCoreBuild
        public let openCore: FileDigest
        public let openRuntime: FileDigest
        /// Every driver of the download, by file name. Nil if they are not known, which is the case before 1.0.0.
        public let drivers: [EFIPath: FileDigest]?

        public init(version: OpenCoreVersion, type: OpenCoreBuild.BuildType, openCore: FileDigest, openRuntime: FileDigest, drivers: [EFIPath: FileDigest]? = nil) {
            build = OpenCoreBuild(version: version, type: type)
            self.openCore = openCore
            self.openRuntime = openRuntime
            self.drivers = drivers
        }
    }

    public let releases: [Release]

    public init(_ releases: [Release]) {
        self.releases = releases
    }

    public var newestVersion: OpenCoreVersion? { releases.map(\.build.version).max() }

    public func adding(_ more: [Release]) -> ReleaseCatalog { ReleaseCatalog(releases + more) }

    public func identify(_ openCore: FileDigest?) -> OpenCoreIdentification {
        guard let openCore else { return .notInstalled }
        guard let release = releases.first(where: { $0.openCore == openCore }) else { return .notRecognized }
        return .identified(release.build)
    }
}
