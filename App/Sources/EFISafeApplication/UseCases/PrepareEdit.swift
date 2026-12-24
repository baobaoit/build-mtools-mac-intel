import EFISafeDomain

public struct PreparedEdit: Hashable, Sendable {
    public let plan: ChangePlan
    public let report: CheckReport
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

    public func callAsFunction(_ session: EditSession, folder: FolderPath, openCore: OpenCoreBuild) async throws -> (EditSession, PreparedEdit) {
        var session = session
        let edit = try session.startEdit()
        let prepared = try await folders.read(folder)
        let backup = session.backup
        let efi = try await images.contents(of: .original(backup))
        let plan = ChangePlan(folder: prepared.files, efi: efi, config: prepared.config)

        try await images.makeWorkingCopy(of: backup)
        var results: [Check: [Problem]] = [:]
        do {
            try await images.apply(plan.toWrite, from: folder, toWorkingCopyOf: backup)
            results = try await check(.workingCopy(backup), plan: plan, prepared: prepared, efi: efi, openCore: openCore.version)
            results[.freeSpace] = []
        } catch ApplyFailure.full(let needed, let available) {
            results[.freeSpace] = [.notEnoughSpace(needed: needed, available: available)]
        }

        guard let digest = await images.digest(of: .workingCopy(backup)) else { throw ApplyFailure.other("The working copy cannot be read.") }
        let report = CheckReport(results)
        session.finishEdit(edit, plan: plan.state, report: report, image: digest)
        return (session, PreparedEdit(plan: plan, report: report))
    }

    /// Everything is checked on the image that will be written, not on the folder.
    private func check(_ image: Image, plan: ChangePlan, prepared: PreparedFolder, efi: FileTree, openCore: OpenCoreVersion) async throws -> [Check: [Problem]] {
        let result = try await images.contents(of: image)
        let config = prepared.config
        let undeclaredOrMissing = plan.problems
        var results: [Check: [Problem]] = [
            .matchesFolder: plan.mismatches(on: result, folder: prepared.files, efi: efi),
            .declaredFiles: undeclaredOrMissing + config.missingFiles(on: result).filter { !undeclaredOrMissing.contains($0) },
            .openRuntime: try await releases.catalog().openRuntimeProblems(on: result, config: config, openCore: openCore),
            .vault: config.usesVault ? [.vaultEnabled] : [],
        ]
        results[.fileSystem] = try await images.fileSystemError(in: image).map { [.fileSystemDamaged(details: $0)] } ?? []
        results[.undamagedFiles] = result.emptyFiles + (try await images.damagedFiles(in: image)).map { .damagedFile($0) }
        // If ocvalidate cannot run, this check is missing from the report, which blocks writing.
        results[.ocvalidate] = try? await validator.validateConfig(in: image, version: openCore).map { .ocvalidate($0) }
        return results
    }
}
