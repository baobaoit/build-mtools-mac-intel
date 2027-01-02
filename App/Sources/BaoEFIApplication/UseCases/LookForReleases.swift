import BaoEFIDomain

/// Looks for OpenCore releases that the app does not know yet, for example because the prepared folder has one.
public struct LookForReleases: Sendable {
    public enum Outcome: Hashable, Sendable {
        case found([OpenCoreVersion])
        case nothingNew
        case failed(DownloadFailure)
    }

    private let releases: any ReleaseCatalogSource

    public init(releases: any ReleaseCatalogSource) {
        self.releases = releases
    }

    public func callAsFunction() async -> Outcome {
        let known = ((try? await releases.catalog())?.releases ?? []).map(\.build.version)
        do throws(DownloadFailure) {
            let new = Set(try await releases.update().releases.map(\.build.version)).subtracting(known)
            return new.isEmpty ? .nothingNew : .found(new.sorted())
        } catch {
            return .failed(error)
        }
    }
}
