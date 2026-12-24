import BaoEFIDomain

public enum OpenCoreReadiness: Hashable, Sendable {
    case ready(OpenCoreBuild)
    case notInstalled
    case notRecognized
    case validatorUnavailable(OpenCoreBuild, DownloadFailure)
}

/// Finds out which OpenCore an EFI uses and gets the matching ocvalidate.
public struct PrepareOpenCore: Sendable {
    private let images: any ImageStore
    private let releases: any ReleaseCatalogSource
    private let validator: any Validator

    public init(images: any ImageStore, releases: any ReleaseCatalogSource, validator: any Validator) {
        self.images = images
        self.releases = releases
        self.validator = validator
    }

    /// Only recognizes the version, without downloading anything.
    public func identify(_ backup: Backup) async throws -> OpenCoreIdentification {
        try await releases.catalog().identify(try await images.contents(of: .original(backup))[Self.openCore])
    }

    private static let openCore = EFIPath("OpenCore.efi")

    public func callAsFunction(for backup: Backup, lookForNewReleases: Bool = false) async throws -> OpenCoreReadiness {
        let openCore = try await images.contents(of: .original(backup))[Self.openCore]
        let catalog = lookForNewReleases ? try await releases.update() : try await releases.catalog()

        switch catalog.identify(openCore) {
        case .notInstalled: return .notInstalled
        case .notRecognized: return .notRecognized
        case .identified(let build):
            do {
                if await !validator.isInstalled(for: build.version) { try await validator.install(for: build.version) }
                return .ready(build)
            } catch {
                return .validatorUnavailable(build, error)
            }
        }
    }
}
