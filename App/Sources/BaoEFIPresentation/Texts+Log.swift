import BaoEFIApplication
import BaoEFIDomain

// What goes to the log. No serial number may get here, see `LogEvent`.
extension LogEvent {
    /// Closing a password dialog is not an error.
    static func failure(_ area: Area, _ what: String, _ error: any Error, backup: String? = nil) -> LogEvent {
        guard let message = Texts.message(for: error) else { return LogEvent(area, "\(what): cancelled", backup: backup) }
        return LogEvent(.error, area, "\(what): failed", details: [message], backup: backup)
    }

    static func found(_ partitions: PartitionList) -> LogEvent {
        let entries = partitions.entries
        return LogEvent(
            entries.contains { $0.lock != nil } ? .warning : .info, .drives,
            entries.isEmpty ? "No EFI partition found" : "Found \(entries.count) EFI \(entries.count == 1 ? "partition" : "partitions"): \(entries.map(\.partition.device).joined(separator: ", "))",
            details: entries.map { entry in
                let connection = switch entry.partition.connection { case .internal: "internal"; case .usb: "USB"; case .other: "external" }
                return "\(entry.partition.device): \(entry.partition.driveName), \(connection)" + (entry.lock.map { ". \(Texts.reason(for: $0))" } ?? "")
            }
        )
    }

    static func copied(_ copied: CopiedEFI, _ device: String, took time: Duration) -> LogEvent {
        LogEvent(
            copied.warnings.isEmpty ? .info : .warning, .copy, "\(device): copied, both reads are the same",
            details: ["Took \(time.inSeconds)"] + copied.warnings.map(\.title), backup: copied.session.backup.id
        )
    }

    static func identified(_ readiness: OpenCoreReadiness) -> LogEvent {
        switch readiness {
        case .ready(let build): LogEvent(.openCore, "Found OpenCore \(Texts.name(of: build)), ocvalidate is ready")
        case .notInstalled: LogEvent(.warning, .openCore, "OpenCore not found")
        case .notRecognized: LogEvent(.warning, .openCore, "OpenCore not recognized")
        case .validatorUnavailable(let build, let failure):
            LogEvent(.error, .openCore, "ocvalidate \(build.version) could not be downloaded", details: [Texts.text(for: failure)])
        }
    }

    static func looked(_ outcome: LookForReleases.Outcome) -> LogEvent {
        switch outcome {
        case .found(let versions): LogEvent(.openCore, "Found new releases: \(Texts.list(versions))")
        case .nothingNew: LogEvent(.openCore, "No new releases found")
        case .failed(let failure): LogEvent(.error, .openCore, "Looking for new releases: failed", details: [Texts.text(for: failure)])
        }
    }

    static func read(_ edit: PreparedEdit, _ folder: FolderPath) -> LogEvent {
        let changes = edit.plan.toWrite
        let openCore = if let change = edit.openCore.logged { [change] } else if let build = edit.openCore.offer.build {
            ["OpenCore.efi: kept, the folder has \(Texts.name(of: build))"]
        } else { [String]() }
        return LogEvent(
            .edit, changes.isEmpty ? "Folder read: no changes" : "Folder read: \(changes.count) \(changes.count == 1 ? "change" : "changes")",
            details: [folder.path] + openCore + changes.map { "\(Texts.name(of: $0.action)) \($0.path)" } + DriveSetting.allCases.compactMap { setting in
                Texts.name(of: edit.settings.result(of: setting)).map { "\(Texts.name(of: setting)): \($0)" }
            }
        )
    }

    static func checked(_ edit: PreparedEdit) -> LogEvent {
        let report = edit.report, openCore = edit.openCore, warnings = edit.warnings.map(\.text)
        if report.passed {
            if warnings.isEmpty { return LogEvent(.checks, "All checks passed") }
            return LogEvent(.warning, .checks, "All checks passed, \(ChangeList.count(warnings.count, "warning"))", details: warnings)
        }
        let count = report.problems.count, notRun = report.notRun.map { "Could not run: \(Texts.title(of: $0, openCore: openCore.afterWrite.version))" }
            + (openCore.validatorFailure.map { [Texts.text(for: $0)] } ?? []) + warnings
        if count == 0 { return LogEvent(.warning, .checks, "Some checks could not run", details: notRun) }
        return LogEvent(.error, .checks, "\(count) \(count == 1 ? "problem" : "problems") found", details: report.problems.map(title) + notRun)
    }

    /// ocvalidate decides itself what it says, so its words about the serial numbers stay out.
    private static func title(of problem: Problem) -> String {
        func naming(_ names: [String], _ problem: Problem) -> String { problem.title + (names.count > 1 ? ": \(names.joined(separator: ", "))" : "") }
        switch problem {
        case .missingKeys(let keys, _): return naming(keys.map(\.name), problem)
        case .missingSections(let sections, _): return naming(sections.map(\.description), problem)
        case .unusedKeys(let keys, let openCore):
            // In a damaged file, a serial number can stand where the name of a key should be.
            let keys = keys.map { key in
                let isSafe = key.isKnown || !key.places.contains { $0.path.first == "PlatformInfo" }
                return isSafe ? key : UnusedConfigKey(name: "one in PlatformInfo", places: key.places)
            }
            return naming(keys.map(\.name), .unusedKeys(keys, openCore: openCore))
        default: break
        }
        guard case .ocvalidate(let message) = problem.withoutSource else { return problem.title }
        let words = Set(message.split { !$0.isLetter }.map(String.init))
        let isAboutSerials = words.contains("PlatformInfo") || DriveKey.allCases.contains { $0.setting == .serials && words.contains($0.rawValue) }
        return isAboutSerials ? "ocvalidate: a message about PlatformInfo, which is not logged" : problem.title
    }

    static func started(_ writing: AppModel.Writing, _ device: String, details: [String] = []) -> LogEvent {
        LogEvent(writing.kind.area, "\(device): \(writing.kind.name) started", details: details, backup: writing.backup.id)
    }

    static func ended(_ writing: AppModel.Writing, _ outcome: WriteOutcome, _ device: String) -> LogEvent {
        let isFine = [.written, .restored, .notWritten(.cancelled)].contains(outcome)
        return LogEvent(
            isFine ? .info : .error, writing.kind.area, "\(device): \(Texts.title(of: outcome, writing.kind))",
            details: isFine ? [] : [Texts.details(of: outcome, writing, drive: device)], backup: writing.backup.id
        )
    }
}

extension Texts {
    static func name(of setting: DriveSetting) -> String {
        switch setting {
        case .target: "Target"
        case .applePanic: "ApplePanic"
        case .serials: "Serial numbers"
        }
    }

    /// Nil if there is nothing to tell.
    fileprivate static func name(of result: DriveSettings.Result) -> String? {
        switch result {
        case .unchanged: nil
        case .keep: "kept from the EFI"
        case .useFolder: "from the folder"
        case .setTo(let target): "set to \(target)"
        case .undecided: "not chosen yet"
        case .unusable: "no usable value"
        }
    }

    fileprivate static func name(of action: ChangePlan.Action) -> String {
        switch action {
        case .replace: "Replace"
        case .update: "Update"
        case .add: "Add"
        case .remove: "Remove"
        case .keep: "Keep"
        case .unchanged: "Unchanged"
        case .blocked: "Blocked"
        }
    }
}

private extension AppModel.Writing.Kind {
    var area: LogEvent.Area { self == .edit ? .write : .restore }

    var name: String {
        switch self {
        case .edit: "write"
        case .restoreOpenCore: "restore of EFI/OC"
        case .restore: "restore of the whole partition"
        case .repair: "repair of the whole partition"
        }
    }
}

private extension Problem {
    var withoutSource: Problem { if case .ocvalidateOnKept(let message, _) = self { .ocvalidate(message) } else { self } }
}

private extension Duration {
    /// Such as "19.4 s".
    var inSeconds: String {
        let tenths = components.seconds * 10 + components.attoseconds / 100_000_000_000_000_000
        return "\(tenths / 10).\(tenths % 10) s"
    }
}
