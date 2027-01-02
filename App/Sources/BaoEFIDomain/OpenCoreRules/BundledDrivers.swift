// Drivers that come with OpenCore and belong to one version of it (docs/PLAN.md, section 4).
// Several releases may share the same file.
extension ReleaseCatalog {
    /// What is wrong with the enabled ones on an EFI that will have this OpenCore.
    public func bundledDriverFindings(
        on efi: FileTree, config: ConfigDeclarations, openCore: OpenCoreBuild, isUpgrade: Bool
    ) -> (problems: [Problem], warnings: [Warning]) {
        var problems: [Problem] = [], warnings: [Warning] = []
        // Without the drivers of this version, only OpenRuntime.efi can be judged.
        let areDriversKnown = areDriversKnown(of: openCore.version)
        for driver in config.drivers where driver.isEnabled {
            let path = EFIPath("Drivers") / driver.path, name = EFIPath(driver.path.name), isOpenRuntime = name == Self.openRuntime
            guard let digest = efi[path], isOpenRuntime || (areDriversKnown && isBundled(name)) else { continue }
            let builds = builds(with: name, digest), found = builds.map(\.version).max()
            if !builds.contains(where: { $0.version == openCore.version }) {
                // OpenCore stops at boot with a wrong OpenRuntime.efi. It does not notice every other wrong driver.
                if isOpenRuntime {
                    problems.append(.openRuntimeMismatch(path, found: found, needed: openCore.version))
                } else if isUpgrade {
                    problems.append(.bundledDriverMismatch(path, found: found, needed: openCore.version))
                } else {
                    warnings.append(.bundledDriverMismatch(path, found: found, openCore: openCore.version))
                }
            } else if !builds.contains(openCore) {
                warnings.append(.bundledDriverOfOtherBuild(path, openCore: openCore))
            }
        }
        return (problems, warnings)
    }

    /// Nil if it is not a driver of OpenCore, or not an official one.
    /// - Parameter openCore: on the same side. It counts if the file belongs to several versions.
    public func version(ofDriver driver: EFIPath, _ digest: FileDigest, openCore: OpenCoreVersion?) -> OpenCoreVersion? {
        let versions = builds(with: EFIPath(driver.name), digest).map(\.version)
        return versions.first { $0 == openCore } ?? versions.max()
    }

    /// Whether it has the name of a driver that comes with OpenCore, but is not in any release.
    /// - Parameter openCore: on the same side. Nothing is said if the drivers of this version are not known.
    public func isUnofficial(driver: EFIPath, _ digest: FileDigest, openCore: OpenCoreVersion) -> Bool {
        let name = EFIPath(driver.name)
        return (name == Self.openRuntime || (areDriversKnown(of: openCore) && isBundled(name))) && builds(with: name, digest).isEmpty
    }

    private static let openRuntime = EFIPath("OpenRuntime.efi")

    private func areDriversKnown(of version: OpenCoreVersion) -> Bool { releases.contains { $0.build.version == version && $0.drivers != nil } }

    private func isBundled(_ name: EFIPath) -> Bool { releases.contains { $0.drivers?[name] != nil } }

    private func builds(with name: EFIPath, _ digest: FileDigest) -> [OpenCoreBuild] {
        releases.filter { (name == Self.openRuntime ? $0.openRuntime : $0.drivers?[name]) == digest }.map(\.build)
    }
}
