import BaoEFIApplication
import BaoEFIDomain

extension ChangeList {
    /// The line for OpenCore.efi, above all others.
    public struct OpenCoreRow: Hashable, Sendable {
        /// RELEASE or DEBUG, and what the folder has if that is the other one.
        public let details: String
        public let onEFI: String
        public let inFolder: String
        public let result: String
        public let tone: Tone
        /// Empty if there is nothing to choose.
        public let options: [Setting.Option]

        public var name: String { "OpenCore.efi" }

        init(_ edit: PreparedEdit) {
            let openCore = edit.openCore, type = openCore.onEFI.type, build = openCore.offer.build
            details = Texts.name(of: type) + (build.map { $0.type == type ? "" : ", folder has \(Texts.name(of: $0.type))" } ?? "")
            onEFI = "\(openCore.onEFI.version)"
            inFolder = switch openCore.offer {
            case .notInFolder: "–"
            case .same: "\(openCore.onEFI.version)"
            case .upgrade(let build), .otherBuild(let build): "\(build.version)"
            case .older(let version): "\(version)"
            case .notRecognized: ChangeList.unofficial
            case .unusable(let file) where file.path == ChangePlan.openCoreFile: file.reason.name
            case .unusable, .tooOldOnEFI: ChangeList.present
            }
            options = switch openCore.offer {
            case .upgrade(let build): Self.options("upgrade to \(build.version)")
            case .otherBuild(let build): Self.options(Texts.name(of: build.type))
            default: []
            }
            let problems = edit.report.problems.count { $0.path == ChangePlan.openCoreFile }
            (result, tone) = switch openCore.offer {
            case _ where problems > 0: (ChangeList.count(problems, "problem"), .problem)
            case .same: ("Unchanged", .neutral)
            case _ where openCore.choice == .keep: ("Keep from EFI", .neutral)
            case .upgrade: ("Upgrade", .change)
            default: ("Use folder", .change)
            }
        }

        private static func options(_ remark: String) -> [Setting.Option] {
            [.init(source: .efi, title: "Keep from EFI", isUsable: true), .init(source: .folder, title: "Use folder (\(remark))", isUsable: true)]
        }
    }
}

extension OpenCoreInEdit {
    /// For the summary of the folder. Nil if it has none.
    var nameInFolder: String? {
        switch offer {
        case .notInFolder: nil
        case .same: "OpenCore \(onEFI.version)"
        case .upgrade(let build), .otherBuild(let build): "OpenCore \(build.version)"
        case .older(let version): "OpenCore \(version)"
        case .notRecognized, .unusable, .tooOldOnEFI: "OpenCore.efi"
        }
    }

    /// From what to what, with RELEASE or DEBUG only if that changes too.
    var change: String {
        onEFI.type == afterWrite.type ? "\(onEFI.version) → \(afterWrite.version)" : "\(Texts.name(of: onEFI)) → \(Texts.name(of: afterWrite))"
    }

    /// For Review.
    var changeDetails: String { onEFI.version == afterWrite.version ? change : "Upgrade \(change)" }

    /// For the log, which always tells RELEASE from DEBUG. Nil if it stays.
    var logged: String? { choice == .keep ? nil : "OpenCore: \(Texts.name(of: onEFI)) → \(Texts.name(of: afterWrite))" }
}

private extension UnusableFile.Reason {
    /// In the table.
    var name: String {
        switch self {
        case .empty: "Empty"
        case .damaged: "Damaged"
        case .link: "Link"
        case .unreadable: "Unreadable"
        case .nameClash: "Unusable"
        }
    }

    /// After the name of the file.
    var text: String {
        switch self {
        case .empty: "is empty"
        case .damaged: "is damaged"
        case .link: "is only a link"
        case .unreadable: "cannot be read"
        case .nameClash: "is there twice, with different letter case"
        }
    }
}

/// What to say about OpenCore.efi below the table.
public struct OpenCoreNote: Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        case info, suggestion, warning, problem
    }

    public enum Action: Hashable, Sendable {
        case upgrade(OpenCoreVersion)
        case lookForReleases
        /// Reads the folder again, which also downloads ocvalidate.
        case tryAgain
    }

    public let kind: Kind
    public let title: String?
    public let text: String
    public let action: Action?

    init(_ kind: Kind, title: String? = nil, _ text: String, _ action: Action? = nil) {
        self.kind = kind
        self.title = title
        self.text = text
        self.action = action
    }

    /// Nil if there is nothing to explain.
    public init?(_ openCore: OpenCoreInEdit) {
        if let failure = openCore.validatorFailure {
            self.init(.problem, "ocvalidate \(openCore.afterWrite.version) could not be downloaded, so your files cannot be checked. \(Texts.text(for: failure))", .tryAgain)
            return
        }
        guard openCore.choice == .keep else { return nil }
        let old = openCore.onEFI.version
        switch openCore.offer {
        case .notInFolder, .same: return nil
        case .upgrade(let build):
            self.init(
                .suggestion, title: "Your folder is for OpenCore \(build.version)",
                "This EFI stays on \(old) unless you choose Use folder for OpenCore.efi.", .upgrade(build.version)
            )
        case .otherBuild(let build): self.init(.info, "Use folder changes the build to \(Texts.name(of: build.type)). The version stays \(old).")
        case .older: self.init(.info, "BaoEFI does not go back to an older version. Restore a backup instead.")
        case .notRecognized:
            self.init(.info, "OpenCore.efi in your folder is not a release this app knows. It may be newer, a custom build or signed.", .lookForReleases)
        case .unusable(let file):
            let isItself = file.path == ChangePlan.openCoreFile
            self.init(
                .warning, "\(file.path) in your folder \(file.reason.text), so \(isItself ? "it cannot be used" : "OpenCore.efi cannot be used either"). "
                    + "Everything else in the folder still can."
            )
        case .tooOldOnEFI:
            self.init(.info, "BaoEFI upgrades only from OpenCore 1.0.0 or newer, because too many settings have changed since \(old).")
        }
    }
}

extension AppModel.Review {
    private var openCore: OpenCoreInEdit { edit.openCore }
    private var isChanged: Bool { openCore.choice != .keep }

    /// What happens to OpenCore, for the list of facts.
    public var openCoreText: String { isChanged ? openCore.change : "\(openCore.onEFI.version), not changed" }

    /// That it may not start, which no check can find out. Nil if OpenCore stays as it is.
    public var startNote: Note? {
        guard isChanged else { return nil }
        return Note(
            title: edit.settings.kind == .usb ? "Try it before you rely on it" : "Try it on a USB drive first",
            details: "BaoEFI cannot tell whether this Mac starts with OpenCore \(name(of: openCore.afterWrite)), or whether your kexts work with it."
        )
    }

    /// What the way back is. Nil if OpenCore stays as it is.
    public var backupNote: Note? {
        guard isChanged else { return nil }
        return Note(
            title: "The backup has OpenCore \(name(of: openCore.onEFI))",
            details: "If this Mac does not start, start from your rescue USB and restore it."
        )
    }

    /// RELEASE or DEBUG matters only if that changes.
    private func name(of build: OpenCoreBuild) -> String {
        openCore.onEFI.type == openCore.afterWrite.type ? "\(build.version)" : Texts.name(of: build)
    }
}
