import BaoEFIApplication
import BaoEFIDomain

/// One line of a list that shows how far something has come, or what was checked.
public struct ProgressStep: Hashable, Sendable, Identifiable {
    public enum State: Hashable, Sendable {
        case waiting, current, done, failed
        /// Done, but there is something to know.
        case warning
    }

    public let title: String
    public let detail: String?
    public let state: State

    public var id: String { title }

    init(_ title: String, detail: String? = nil, _ state: State) {
        self.title = title
        self.detail = detail
        self.state = state
    }
}

// MARK: Copy

extension ProgressStep {
    private static let password = "Waiting for your password"

    public static func copying(_ stage: Stage) -> [ProgressStep] {
        [
            ProgressStep("Read the EFI twice and compare", detail: stage == .waitingForPassword ? password : nil, .current),
            ProgressStep("Save a backup", .waiting),
            ProgressStep("Identify OpenCore and get ocvalidate", .waiting),
        ]
    }

    public static var identifying: [ProgressStep] {
        copied + [ProgressStep("Identifying OpenCore and getting ocvalidate", detail: "From github.com/acidanthera/OpenCorePkg, unless it was downloaded before", .current)]
    }

    public static func identified(_ readiness: OpenCoreReadiness) -> [ProgressStep] {
        switch readiness {
        case .ready(let build): copied + [found(build), ProgressStep("ocvalidate \(build.version) is ready", .done)]
        case .validatorUnavailable(let build, let failure):
            copied + [found(build), ProgressStep("Get ocvalidate \(build.version)", detail: Texts.text(for: failure), .failed)]
        case .notRecognized: copied + [ProgressStep("OpenCore.efi", detail: "Not an official release that this app knows", .failed)]
        case .notInstalled: copied + [ProgressStep("OpenCore not found", detail: "There is no EFI/OC/OpenCore.efi", .failed)]
        }
    }

    private static var copied: [ProgressStep] {
        [ProgressStep("Read the EFI twice and compared", .done), ProgressStep("Saved a backup", .done)]
    }

    private static func found(_ build: OpenCoreBuild) -> ProgressStep {
        ProgressStep("Found OpenCore \(Texts.name(of: build))", detail: "OpenCore.efi matches the official release", .done)
    }
}

// MARK: Checks

extension ProgressStep {
    public static func checks(_ edit: PreparedEdit) -> [ProgressStep] {
        let report = edit.report, openCore = edit.openCore.afterWrite.version, isAdapted = edit.settings.expected != edit.settings.inFolder
        // Boot menu files count only if OpenCore changes.
        return Check.allCases.filter { $0 != .bootMenuFiles || edit.openCore.choice != .keep }.map { check in
            let problems = report.problems(of: check), warnings = edit.warnings.count { $0.check == check }
            let title = Texts.title(of: check, openCore: openCore)
            if report.notRun.contains(check) { return ProgressStep(title, detail: "Could not run", .failed) }
            let detail = check == .matchesFolder && isAdapted ? "Except the drive-specific settings" : nil
            if problems.isEmpty && warnings == 0 { return ProgressStep(title, detail: detail, .done) }
            let counts = (problems.isEmpty ? [] : [summary(of: problems)]) + (warnings == 0 ? [] : [ChangeList.count(warnings, "warning")])
            return ProgressStep(title, detail: counts.joined(separator: ", "), problems.isEmpty ? .warning : .failed)
        }
    }

    /// Keys that are missing are one problem, however many they are.
    private static func summary(of problems: [Problem]) -> String {
        if problems.count == 1, case .missingKeys(let keys, _) = problems[0] { return ChangeList.count(keys.count, "missing key") }
        return ChangeList.count(problems.count, "problem")
    }
}

private extension Warning {
    /// The line that it is counted in.
    var check: Check {
        switch self {
        case .bundledDriverMismatch, .bundledDriverOfOtherBuild: .bundledDrivers
        case .mayNeedBootMenuFiles, .bootMenuNotChecked: .bootMenuFiles
        }
    }
}

// MARK: Write

extension ProgressStep {
    /// - Parameter device: such as `disk0s1`.
    public static func writing(_ writing: AppModel.Writing, device: String) -> [ProgressStep] {
        let steps = titles(writing.kind, device)
        return switch writing.phase {
        case .before: [ProgressStep(steps.before, detail: writing.isWaitingForPassword ? password : nil, .current), ProgressStep(steps.write, .waiting), ProgressStep(steps.compare, .waiting)]
        case .writing: [ProgressStep(steps.before, .done), ProgressStep(steps.write, .current), ProgressStep(steps.compare, .waiting)]
        case .verifying: [ProgressStep(steps.before, .done), ProgressStep(steps.write, .done), ProgressStep(steps.compare, .current)]
        case .restoring: [ProgressStep(steps.before, .done), ProgressStep(steps.write, .failed), ProgressStep(putBack, .current)]
        }
    }

    public static func finished(_ finished: AppModel.Finished, device: String) -> [ProgressStep] {
        let steps = titles(finished.writing.kind, device)
        let before = ProgressStep(steps.before, .done)
        let failed = ProgressStep(steps.write, detail: "The data on the drive did not match", .failed)
        return switch finished.outcome {
        case .written, .restored: [before, ProgressStep(steps.write, .done), ProgressStep(steps.compare, .done), ProgressStep("The backup is kept", .done)]
        case .rolledBack: [before, failed, ProgressStep(putBack, .done)]
        case .damaged: [before, failed, ProgressStep(putBack, .failed)]
        case .interrupted: [before, ProgressStep(steps.write, detail: "This step did not finish", .failed)]
        case .notWritten: [ProgressStep(steps.before, detail: Texts.title(of: finished.outcome, finished.writing.kind), .failed)]
        }
    }

    private static let putBack = "Put the original EFI back and compare"

    private static func titles(_ kind: AppModel.Writing.Kind, _ device: String) -> (before: String, write: String, compare: String) {
        switch kind {
        case .edit: ("Check that the EFI has not changed", "Write the edited copy to \(device)", "Read it back and compare")
        case .restoreOpenCore: ("Back up the current EFI", "Write EFI/OC from the backup to \(device)", "Read it back and compare")
        case .restore, .repair: ("Check the backup", "Write the backup to \(device)", "Read it back and compare")
        }
    }
}
