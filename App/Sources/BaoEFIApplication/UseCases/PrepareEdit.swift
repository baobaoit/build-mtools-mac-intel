import BaoEFIDomain

public struct PreparedEdit: Hashable, Sendable {
    public let plan: ChangePlan
    public let report: CheckReport
    /// Empty or damaged files on the EFI that config.plist does not mention. They are harmless and stay where they are.
    public let unusedBrokenFiles: [EFIPath]
    /// Versions of the kexts, by path.
    public let versionsOnEFI: [EFIPath: String]
    public let versionsInFolder: [EFIPath: String]
}

/// Reads the prepared folder, applies it to a fresh working copy and checks the result.
public struct PrepareEdit: Sendable {
    private let folders: any PreparedFolderReader
    private let images: any ImageStore
    private let releases: any ReleaseCatalogSource
    private let validator: any Validator

    public init(folders: any PreparedFolderReader, images: any ImageStore, releases: any ReleaseCatalogSource, validator: any Validator) {
        self.folders = folders
        self.images = images
        self.releases = releases
        self.validator = validator
    }

    /// The returned session replaces the old one even if the result is a failure,
    /// because an earlier result must not be written after the folder was read again.
    public func callAsFunction(_ session: EditSession, folder: FolderPath, openCore: OpenCoreBuild) async throws(WriteRefusal) -> (EditSession, Result<PreparedEdit, any Error>) {
        var session = session
        let edit = try session.startEdit()
        do {
            let (prepared, image) = try await prepare(session.backup, folder: folder, openCore: openCore.version)
            session.finishEdit(edit, plan: prepared.plan.state, report: prepared.report, image: image)
            return (session, .success(prepared))
        } catch {
            return (session, .failure(error))
        }
    }

    private func prepare(_ backup: Backup, folder: FolderPath, openCore: OpenCoreVersion) async throws -> (PreparedEdit, FileDigest) {
        let prepared = try await folders.read(folder)
        let efi = try await images.contents(of: .original(backup))
        let plan = ChangePlan(folder: prepared.files, efi: efi, config: prepared.config)

        try await images.makeWorkingCopy(of: backup)
        var results: [Check: [Problem]] = [:]
        var unusedBrokenFiles: [EFIPath] = []
        do {
            try await images.apply(plan.toWrite, from: folder, toWorkingCopyOf: backup)
            let result = try await images.contents(of: .workingCopy(backup))
            let damaged = try await images.damagedFiles(in: .workingCopy(backup))
            unusedBrokenFiles = (prepared.config.unusedEmptyFiles(on: result) + damaged.filter(prepared.config.isUnused)).sorted()
            results = try await check(.workingCopy(backup), contents: result, damaged: damaged, plan: plan, prepared: prepared, efi: efi, openCore: openCore)
            results[.freeSpace] = []
        } catch ApplyFailure.full(let needed, let available) {
            results[.freeSpace] = [.notEnoughSpace(needed: needed, available: available)]
        }

        guard let digest = await images.digest(of: .workingCopy(backup)) else { throw ApplyFailure.other("The working copy cannot be read.") }
        let edit = PreparedEdit(
            plan: plan, report: CheckReport(results), unusedBrokenFiles: unusedBrokenFiles,
            versionsOnEFI: try await images.kextVersions(in: .original(backup)), versionsInFolder: prepared.kextVersions
        )
        return (edit, digest)
    }

    /// Everything is checked on the image that will be written, not on the folder.
    private func check(
        _ image: Image, contents result: FileTree, damaged: [EFIPath], plan: ChangePlan, prepared: PreparedFolder, efi: FileTree, openCore: OpenCoreVersion
    ) async throws -> [Check: [Problem]] {
        let config = prepared.config
        let undeclaredOrMissing = plan.problems
        var results: [Check: [Problem]] = [
            .matchesFolder: plan.mismatches(on: result, folder: prepared.files, efi: efi),
            .declaredFiles: undeclaredOrMissing + config.missingFiles(on: result).filter { !undeclaredOrMissing.contains($0) },
            .openRuntime: try await releases.catalog().openRuntimeProblems(on: result, config: config, openCore: openCore),
            .vault: config.usesVault ? [.vaultEnabled] : [],
        ]
        results[.fileSystem] = try await images.fileSystemError(in: image).map { [.fileSystemDamaged(details: $0)] } ?? []
        results[.undamagedFiles] = config.emptyFiles(on: result) + damaged.filter { !config.isUnused($0) }.map { .damagedFile($0) }
        // If ocvalidate cannot run, this check is missing from the report, which blocks writing.
        results[.ocvalidate] = try? await validator.validateConfig(in: image, version: openCore).map { .ocvalidate($0) }
        return results
    }
}
