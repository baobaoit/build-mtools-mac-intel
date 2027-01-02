import BaoEFIDomain

public struct PreparedEdit: Hashable, Sendable {
    public let plan: ChangePlan
    public let report: CheckReport
    /// Where the settings of the drive in config.plist come from.
    public let settings: DriveSettings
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
    private let configs: any ConfigEditor
    private let releases: any ReleaseCatalogSource
    private let validator: any Validator

    public init(
        folders: any PreparedFolderReader, images: any ImageStore, configs: any ConfigEditor, releases: any ReleaseCatalogSource, validator: any Validator
    ) {
        self.folders = folders
        self.images = images
        self.configs = configs
        self.releases = releases
        self.validator = validator
    }

    /// The returned session replaces the old one even if the result is a failure,
    /// because an earlier result must not be written after the folder was read again.
    /// - Parameter choices: settings of the drive that should not come from the usual place.
    public func callAsFunction(
        _ session: EditSession, folder: FolderPath, openCore: OpenCoreBuild, choices: DriveChoices = DriveChoices()
    ) async throws(WriteRefusal) -> (EditSession, Result<PreparedEdit, any Error>) {
        var session = session
        let edit = try session.startEdit()
        do {
            let (prepared, image) = try await prepare(session.backup, session.kind, folder: folder, openCore: openCore, choices: choices)
            session.finishEdit(edit, plan: prepared.plan.state, report: prepared.report, image: image)
            return (session, .success(prepared))
        } catch {
            return (session, .failure(error))
        }
    }

    private func prepare(
        _ backup: Backup, _ kind: DriveKind, folder: FolderPath, openCore: OpenCoreBuild, choices: DriveChoices
    ) async throws -> (PreparedEdit, FileDigest) {
        let prepared = try await folders.read(folder)
        let efi = try await images.contents(of: .original(backup))
        let configOnEFI = try await images.configFile(in: .original(backup))
        let settings = DriveSettings(kind, onEFI: await values(in: configOnEFI), inFolder: await configs.values(in: prepared.configFile), choices: choices)
        let config = try await adapt(prepared.configFile, to: settings, onEFI: configOnEFI)
        let files = prepared.files.replacing(Self.configPath, with: config.digest)
        let plan = ChangePlan(folder: files, efi: efi, config: prepared.config)

        let image = Image.workingCopy(backup)
        try await images.makeWorkingCopy(of: backup)
        var results: [Check: [Problem]] = [:]
        var unusedBrokenFiles: [EFIPath] = []
        do {
            try await images.apply(plan.toWrite, from: folder, config: config, toWorkingCopyOf: backup)
            let result = try await images.contents(of: image)
            let damaged = try await images.damagedFiles(in: image)
            unusedBrokenFiles = (prepared.config.unusedEmptyFiles(on: result) + damaged.filter(prepared.config.isUnused)).sorted()
            results = try await check(image, contents: result, damaged: damaged, plan: plan, config: prepared.config, settings: settings, openCore: openCore)
            let mismatches = plan.mismatches(on: result, folder: files, efi: efi) + (try await configProblems(on: image, folder: prepared.configFile, settings))
            results[.matchesFolder] = mismatches.reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
            results[.freeSpace] = []
        } catch ApplyFailure.full(let needed, let available) {
            results[.freeSpace] = [.notEnoughSpace(needed: needed, available: available)]
        }

        guard let digest = await images.digest(of: image) else { throw ApplyFailure.other("The working copy cannot be read.") }
        let edit = PreparedEdit(
            plan: plan, report: CheckReport(results), settings: settings, unusedBrokenFiles: unusedBrokenFiles,
            versionsOnEFI: try await images.kextVersions(in: .original(backup)), versionsInFolder: prepared.kextVersions
        )
        return (edit, digest)
    }

    /// The config.plist of the folder with the settings of the drive in it.
    private func adapt(_ config: ConfigFile, to settings: DriveSettings, onEFI: ConfigFile?) async throws -> ConfigFile {
        if settings.hasUnclearFolder { return config }
        var values: [DriveKey: NewConfigValue] = [:]
        if let onEFI { for key in settings.keysToKeep { values[key] = .copied(from: onEFI) } }
        if let target = settings.targetToSet { values[.target] = .number(target) }
        return values.isEmpty ? config : try await configs.replacing(values, in: config)
    }

    private func values(in config: ConfigFile?) async -> DriveValues {
        if let config { await configs.values(in: config) } else { .unreadable }
    }

    /// Everything is checked on the image that will be written, not on the folder.
    private func check(
        _ image: Image, contents result: FileTree, damaged: [EFIPath], plan: ChangePlan, config: ConfigDeclarations, settings: DriveSettings, openCore: OpenCoreBuild
    ) async throws -> [Check: [Problem]] {
        let undeclaredOrMissing = plan.problems
        let values = await values(in: try await images.configFile(in: image))
        var results: [Check: [Problem]] = [
            .declaredFiles: undeclaredOrMissing + config.missingFiles(on: result).filter { !undeclaredOrMissing.contains($0) },
            .bundledDrivers: try await releases.catalog().bundledDriverFindings(on: result, config: config, openCore: openCore, isUpgrade: false).problems,
            .bootMenuFiles: [],
            .vault: config.usesVault ? [.vaultEnabled] : [],
            .serials: settings.serialProblems(on: values),
            .logSetting: settings.logProblems(on: values),
        ]
        results[.fileSystem] = try await images.fileSystemError(in: image).map { [.fileSystemDamaged(details: $0)] } ?? []
        results[.undamagedFiles] = config.emptyFiles(on: result) + damaged.filter { !config.isUnused($0) }.map { .damagedFile($0) }
        // If ocvalidate cannot run, this check is missing from the report, which blocks writing.
        results[.ocvalidate] = try? await validator.validateConfig(in: image, version: openCore.version)
            .problems(openCore: openCore.version, config: config, other: settings.problem(fromValidator:))
        return results
    }

    /// The digest only tells that the copy got the config.plist it should get. This tells whether that one was right:
    /// the settings of the drive are the ones the person has seen, and everything else is as in the folder.
    private func configProblems(on image: Image, folder: ConfigFile, _ settings: DriveSettings) async throws -> [Problem] {
        guard let config = try await images.configFile(in: image), await configs.values(in: config) == settings.expected,
              await configs.isSame(config, as: folder) else { return [.copyMismatch(Self.configPath)] }
        return []
    }

    private static let configPath = EFIPath("config.plist")
}
