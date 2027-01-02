import BaoEFIApplication
import BaoEFIDomain
@testable import BaoEFIPresentation
@testable import BaoEFITestSupport
import Testing

private let v108 = OpenCoreVersion("1.0.8")!, v109 = OpenCoreVersion("1.0.9")!

private extension TestApp {
    /// The EFI has OpenCore 1.0.8, the folder 1.0.9.
    static func withUpgrade() async -> TestApp {
        let app = await TestApp()
        await app.mac.set { $0.releases = ReleaseCatalog([.v108, .v109]); $0.folderFiles["OpenCore.efi"] = "a9" }
        return app
    }

    var openCore: OpenCoreInEdit? { editing?.edit?.openCore }
    var isUpgrade: Bool { openCore?.choice == .useFolder(FileDigest("a9")) && openCore?.afterWrite.version == v109 }
}

@MainActor
@Suite("T10.14 Choosing where OpenCore.efi comes from")
struct OpenCoreChoiceTests {
    @Test("Nobody gets an upgrade without choosing it, and choosing it checks everything again")
    func choose() async throws {
        let app = await TestApp.withUpgrade()
        await app.go(to: .edited)
        #expect(app.openCore?.choice == .keep)
        #expect(app.model[usesOpenCoreFrom: .efi])
        #expect(!app.model[usesOpenCoreFrom: .folder])

        await app.mac.clearCalls()
        await app.model.chooseOpenCore(from: .folder)
        #expect(app.isUpgrade)
        #expect(app.model[usesOpenCoreFrom: .folder])
        #expect(!app.model[usesOpenCoreFrom: .efi])
        #expect(await app.mac.calls.first == "read folder")
        #expect(await app.mac.calls.contains("ocvalidate 1.0.9 on working copy"))

        await app.model.chooseOpenCore(from: .efi)
        #expect(app.openCore?.choice == .keep)
        #expect(app.openCore?.afterWrite.version == v108)
    }

    @Test("The menu chooses like the button, whatever value it sets", arguments: [true, false])
    func menu(value: Bool) async throws {
        let app = await TestApp.withUpgrade()
        await app.go(to: .edited)
        app.model[usesOpenCoreFrom: .folder] = value
        #expect(await app.eventually { app.isUpgrade })
    }

    @Test("Reload keeps the choice only for the same OpenCore.efi")
    func reload() async throws {
        let app = await TestApp.withUpgrade()
        await app.go(to: .edited)
        await app.model.chooseOpenCore(from: .folder)
        await app.mac.set { $0.folderFiles["Kexts/Lilu.kext/Contents/Info.plist"] = "3" }
        await app.model.reload()
        #expect(app.isUpgrade)

        // Another build of 1.0.9, and then the first one again: the person chose neither.
        await app.mac.set {
            $0.releases = ReleaseCatalog([.v108, .v109, .init(version: v109, type: .debug, openCore: FileDigest("d9"), openRuntime: FileDigest("e9"))])
            $0.folderFiles["OpenCore.efi"] = "d9"
        }
        await app.model.reload()
        #expect(app.openCore?.choice == .keep)
        #expect(app.openCore?.offer == .upgrade(.init(version: v109, type: .debug)))
        await app.mac.set { $0.folderFiles["OpenCore.efi"] = "a9" }
        await app.model.reload()
        #expect(app.openCore?.choice == .keep)
    }

    @Test("Without ocvalidate the choice stays, and Reload tries to get it again")
    func tryAgain() async throws {
        let app = await TestApp.withUpgrade()
        await app.go(to: .edited)
        await app.mac.set { $0.downloadFailure = .offline }
        await app.model.chooseOpenCore(from: .folder)
        #expect(app.isUpgrade)
        #expect(app.openCore?.validatorFailure == .offline)
        #expect(!app.model.canReview)
        await app.mac.set { $0.downloadFailure = nil }
        await app.model.reload()
        #expect(app.isUpgrade)
        #expect(app.openCore?.validatorFailure == nil)
        #expect(app.model.canReview)
    }

    @Test("A setting of the drive and the way back from Review leave it alone, another folder does not")
    func otherActions() async throws {
        let app = await TestApp.withUpgrade()
        await app.configs(efi: .with(), folder: .with(applePanic: false))
        await app.go(to: .edited)
        await app.model.chooseOpenCore(from: .folder)
        await app.model.choose(.folder, for: .applePanic)
        #expect(app.editing?.edit?.settings.source(of: .applePanic) == .folder)
        #expect(app.isUpgrade)

        app.model.review()
        app.model.backToEdit()
        #expect(app.isUpgrade)

        await app.model.chooseFolder(FolderPath("/Users/me/Other"))
        #expect(app.openCore?.choice == .keep)
    }

    @Test("It survives a folder that cannot be read for a moment")
    func unreadable() async throws {
        let app = await TestApp.withUpgrade()
        await app.go(to: .edited)
        await app.model.chooseOpenCore(from: .folder)
        await app.mac.set { $0.unreadableFolder = UnreadableFolder(.noConfigPlist) }
        await app.model.reload()
        #expect(app.editing?.failure != nil)
        await app.mac.set { $0.unreadableFolder = nil }
        await app.model.reload()
        #expect(app.isUpgrade)
    }

    @Test("Nothing happens when it cannot be chosen, is chosen already, or the folder is being read", arguments: ["a8", "a7", "ff", nil])
    func notPossible(digest: String?) async throws {
        let app = await TestApp.withUpgrade()
        await app.model.chooseOpenCore(from: .folder)
        #expect(app.model.screen == .starting)
        await app.mac.set { $0.folderFiles["OpenCore.efi"] = digest }
        await app.go(to: .edited)
        await app.mac.clearCalls()
        await app.model.chooseOpenCore(from: .folder)
        await app.model.chooseOpenCore(from: .efi)
        #expect(await app.mac.calls.isEmpty)
        #expect(app.openCore?.choice == .keep)

        await app.mac.set { $0.folderFiles["OpenCore.efi"] = "a9" }
        await app.during("read folder", { await app.model.reload() }) {
            await app.model.chooseOpenCore(from: .folder)
            await app.model.lookForReleases()
        }
        #expect(app.openCore?.choice == .keep)
    }
}

@MainActor
@Suite("T10.14 Looking for a new release while editing")
struct LookWhileEditingTests {
    let app: TestApp

    /// OpenCore.efi in the folder is from 1.0.9, which the app does not know yet.
    init() async {
        app = await TestApp()
        await app.mac.set { $0.folderFiles["OpenCore.efi"] = "a9" }
    }

    @Test("A release that is found can be chosen")
    func found() async throws {
        await app.go(to: .edited)
        #expect(app.openCore?.offer == .notRecognized)
        await app.mac.set { $0.newReleases = [.v109] }
        await app.during("look for new releases", { await app.model.lookForReleases() }) {
            #expect(app.editing?.reading == .lookingForReleases)
            #expect(app.editing?.isReading == true)
            #expect(!app.model.canReview)
        }
        #expect(app.openCore?.offer == .upgrade(.init(version: v109, type: .release)))
        #expect(app.openCore?.choice == .keep)
        #expect(app.model.message == nil)
        await app.model.chooseOpenCore(from: .folder)
        #expect(app.isUpgrade)
    }

    @Test("If that does not help, it says so and the changes stay as they were")
    func notFound() async throws {
        await app.go(to: .edited)
        let before = app.model.screen
        await app.mac.clearCalls()
        await app.model.lookForReleases()
        #expect(app.model.message == "There is no new OpenCore release. OpenCore.efi in your folder may be a custom build or signed.")
        #expect(app.model.screen == before)
        #expect(app.model.canReview)
        #expect(await app.mac.calls == ["look for new releases"])

        app.model.message = nil
        await app.mac.set { $0.downloadFailure = .offline }
        await app.model.lookForReleases()
        #expect(app.model.message == "There is no internet connection. Connect this Mac to the internet and try again.")
        #expect(app.model.screen == before)
    }

    @Test("A new release that the file is not from does not help either")
    func otherRelease() async throws {
        await app.mac.set { $0.folderFiles["OpenCore.efi"] = "ff"; $0.newReleases = [.v109] }
        await app.go(to: .edited)
        await app.model.lookForReleases()
        #expect(app.openCore?.offer == .notRecognized)
        #expect(app.model.message == "Found OpenCore 1.0.9, but OpenCore.efi in your folder is not from it. It may be a custom build or signed.")
        #expect(app.lines.contains("INFO OpenCore: Found new releases: 1.0.9"))
    }

    @Test("Not when there is nothing to recognize, and the result of an abandoned search is dropped")
    func notNeeded() async throws {
        await app.go(to: .edited)
        await app.during("look for new releases", { await app.model.lookForReleases() }) { app.model.discard() }
        #expect(app.model.screen == .start)
        #expect(app.model.message == nil)

        await app.mac.set { $0.folderFiles["OpenCore.efi"] = "a8" }
        await app.go(to: .edited)
        await app.mac.clearCalls()
        await app.model.lookForReleases()
        #expect(await app.mac.calls.isEmpty)
    }
}

private let runtime = "Drivers/OpenRuntime.efi", canopy = "Drivers/OpenCanopy.efi", set = "Resources/Image/Acidanthera/GoldenGate/"

private func release(_ version: String, _ type: OpenCoreBuild.BuildType = .release, _ digest: String) -> ReleaseCatalog.Release {
    .init(version: OpenCoreVersion(version)!, type: type, openCore: FileDigest("a\(digest)"), openRuntime: FileDigest("b\(digest)"),
          drivers: [EFIPath("OpenRuntime.efi"): FileDigest("b\(digest)"), EFIPath("OpenCanopy.efi"): FileDigest("c\(digest)")])
}

private extension TestApp {
    /// The EFI has OpenCore 1.0.7 with its drivers and boot menu, the folder 1.0.9 with its drivers.
    static func withWholeUpgrade() async -> TestApp {
        let app = await TestApp()
        await app.mac.set {
            $0.releases = ReleaseCatalog([release("0.9.9", .release, "0"), release("1.0.7", .release, "7"), release("1.0.7", .debug, "1"), release("1.0.9", .release, "9"), release("1.0.9", .debug, "2")])
            $0.efi.merge(["OpenCore.efi": "a7", runtime: "b7", canopy: "c7", "Drivers/HfsPlus.efi": "1", "Resources/Font/Font_1x.png": "1", "Resources/Font/Font_1x.bin": "1"]) { $1 }
            for name in ["Cursor", "Selected", "Selector", "SetDefault", "Left", "Right", "ShutDown", "Restart", "BtnFocus", "Password", "Dot", "Enter", "Lock", "HardDrive", "ExtHardDrive"] {
                $0.efi["\(set)\(name).icns"] = "1"
            }
            $0.folderFiles.merge(["OpenCore.efi": "a9", runtime: "b9", canopy: "c9", "Drivers/HfsPlus.efi": "1", "\(set)CapsLock.icns": "1"]) { $1 }
            $0.config = ConfigDeclarations(
                kexts: [TestApp.lilu], drivers: ["OpenRuntime.efi", "OpenCanopy.efi", "HfsPlus.efi"].map { .init(path: EFIPath($0), isEnabled: true) },
                picker: .init(mode: "External", variant: "Default", uiScale: 1)
            )
        }
        return app
    }

    func edit(upgrade: Bool = false) async throws -> PreparedEdit {
        await go(to: .edited)
        if upgrade { await model.chooseOpenCore(from: .folder) }
        return try #require(editing?.edit)
    }
}

@MainActor
@Suite("T10.15 OpenCore.efi on the Edit screen")
struct OpenCoreRowTests {
    let app: TestApp
    init() async { app = await .withWholeUpgrade() }

    struct Case: Sendable, CustomTestStringConvertible {
        let digest: String?
        var unusable: UnusableFile.Reason?
        var resources: UnusableFile?
        /// Details, the two versions and the result.
        let row: [String]
        var isMenu = false
        let note: String?
        var action: OpenCoreNote.Action?
        let summary: String
        var testDescription: String { row.joined(separator: ", ") }
    }

    nonisolated private static let after = "Everything else in the folder still can."

    @Test("What the row and the note say as long as the one on the EFI stays", arguments: [
        Case(digest: nil, row: ["RELEASE", "1.0.7", "–", "Keep from EFI"], note: nil, summary: ""),
        Case(digest: "a7", row: ["RELEASE", "1.0.7", "1.0.7", "Unchanged"], note: nil, summary: "OpenCore 1.0.7, "),
        Case(digest: "a9", row: ["RELEASE", "1.0.7", "1.0.9", "Keep from EFI"], isMenu: true,
             note: "This EFI stays on 1.0.7 unless you choose Use folder for OpenCore.efi.", action: .upgrade(OpenCoreVersion("1.0.9")!), summary: "OpenCore 1.0.9, "),
        Case(digest: "a2", row: ["RELEASE, folder has DEBUG", "1.0.7", "1.0.9", "Keep from EFI"], isMenu: true,
             note: "This EFI stays on 1.0.7 unless you choose Use folder for OpenCore.efi.", action: .upgrade(OpenCoreVersion("1.0.9")!), summary: "OpenCore 1.0.9, "),
        Case(digest: "a1", row: ["RELEASE, folder has DEBUG", "1.0.7", "1.0.7", "Keep from EFI"], isMenu: true,
             note: "Use folder changes the build to DEBUG. The version stays 1.0.7.", summary: "OpenCore 1.0.7, "),
        Case(digest: "a0", row: ["RELEASE", "1.0.7", "0.9.9", "Keep from EFI"],
             note: "BaoEFI does not go back to an older version. Restore a backup instead.", summary: "OpenCore 0.9.9, "),
        Case(digest: "ff", row: ["RELEASE", "1.0.7", "Unofficial", "Keep from EFI"],
             note: "OpenCore.efi in your folder is not a release this app knows. It may be newer, a custom build or signed.", action: .lookForReleases, summary: "OpenCore.efi, "),
        Case(digest: "a9", unusable: .damaged, row: ["RELEASE", "1.0.7", "Damaged", "Keep from EFI"],
             note: "OpenCore.efi in your folder is damaged, so it cannot be used. \(after)", summary: "OpenCore.efi, "),
        Case(digest: "a9", unusable: .empty, row: ["RELEASE", "1.0.7", "Empty", "Keep from EFI"],
             note: "OpenCore.efi in your folder is empty, so it cannot be used. \(after)", summary: "OpenCore.efi, "),
        Case(digest: "a9", unusable: .link, row: ["RELEASE", "1.0.7", "Link", "Keep from EFI"],
             note: "OpenCore.efi in your folder is only a link, so it cannot be used. \(after)", summary: "OpenCore.efi, "),
        Case(digest: "a9", unusable: .unreadable, row: ["RELEASE", "1.0.7", "Unreadable", "Keep from EFI"],
             note: "OpenCore.efi in your folder cannot be read, so it cannot be used. \(after)", summary: "OpenCore.efi, "),
        Case(digest: "a9", unusable: .nameClash, row: ["RELEASE", "1.0.7", "Unusable", "Keep from EFI"],
             note: "OpenCore.efi in your folder is there twice, with different letter case, so it cannot be used. \(after)", summary: "OpenCore.efi, "),
        Case(digest: "a9", resources: .init(EFIPath("Resources/Image"), .link), row: ["RELEASE", "1.0.7", "Present", "Keep from EFI"],
             note: "Resources/Image in your folder is only a link, so OpenCore.efi cannot be used either. \(after)", summary: "OpenCore.efi, "),
    ])
    func keep(expected: Case) async throws {
        await app.mac.set { $0.folderFiles["OpenCore.efi"] = expected.digest; $0.unusableOpenCore = expected.unusable; $0.resourcesProblem = expected.resources }
        let edit = try await app.edit(), list = ChangeList(edit), row = list.openCore, note = OpenCoreNote(edit.openCore)
        #expect([row.details, row.onEFI, row.inFolder, row.result] == expected.row)
        #expect(row.tone == .neutral)
        #expect(row.options.count == (expected.isMenu ? 2 : 0))
        #expect(note?.text == expected.note)
        #expect(note?.action == expected.action)
        #expect(note?.title == (expected.action == .upgrade(OpenCoreVersion("1.0.9")!) ? "Your folder is for OpenCore 1.0.9" : nil))
        #expect(list.folderSummary == expected.summary + "config.plist, 3 drivers, 1 kext")
        #expect(!list.groups.contains { $0.title == "Resources" })
        #expect(!list.toWrite.contains { $0.name == "OpenCore.efi" })
    }

    @Test("An OpenCore before 1.0.0 is not upgraded, and it says why")
    func tooOld() async throws {
        await app.mac.set { $0.efi["OpenCore.efi"] = "a0"; $0.efi[runtime] = "b0" }
        let edit = try await app.edit()
        #expect(ChangeList(edit).openCore.onEFI == "0.9.9")
        #expect(ChangeList(edit).openCore.inFolder == "Present")
        #expect(OpenCoreNote(edit.openCore)?.text == "BaoEFI upgrades only from OpenCore 1.0.0 or newer, because too many settings have changed since 0.9.9.")
    }

    @Test("After choosing it", arguments: [
        ("a9", "Upgrade", "Use folder (upgrade to 1.0.9)", "1.0.7 → 1.0.9", "Upgrade 1.0.7 → 1.0.9"),
        ("a2", "Upgrade", "Use folder (upgrade to 1.0.9)", "1.0.7 RELEASE → 1.0.9 DEBUG", "Upgrade 1.0.7 RELEASE → 1.0.9 DEBUG"),
        ("a1", "Use folder", "Use folder (DEBUG)", "1.0.7 RELEASE → 1.0.7 DEBUG", "1.0.7 RELEASE → 1.0.7 DEBUG"),
    ])
    func chosen(digest: String, result: String, option: String, text: String, details: String) async throws {
        await app.mac.set {
            $0.folderFiles["OpenCore.efi"] = digest
            $0.folderFiles[runtime] = digest.replacing("a", with: "b"); $0.folderFiles[canopy] = digest.replacing("a", with: "c")
        }
        let edit = try await app.edit(upgrade: true), list = ChangeList(edit)
        #expect(list.openCore.result == result)
        #expect(list.openCore.tone == .change)
        #expect(list.openCore.options.map(\.title) == ["Keep from EFI", option])
        #expect(list.openCore.options.allSatisfy { $0.isUsable })
        #expect(OpenCoreNote(edit.openCore) == nil)
        #expect(list.toWrite.first?.name == "OpenCore.efi")
        #expect(list.toWrite.first?.details == details)
        app.model.review()
        guard case .reviewing(let review) = app.model.screen else { Issue.record("\(edit.report)"); return }
        #expect(review.openCoreText == text)
    }

    @Test("OpenCore.efi that changed after it was read marks its row, which still has its menu")
    func changedMeanwhile() async throws {
        await app.mac.set {
            var files = $0.efi.merging($0.folderFiles) { $1 }
            files["OpenCore.efi"] = "ff"
            $0.sabotage = files
        }
        let row = ChangeList(try await app.edit(upgrade: true)).openCore
        #expect(row.result == "1 problem")
        #expect(row.tone == .problem)
        #expect(row.options.count == 2)
    }

    @Test("Without the new ocvalidate it says why, and what to do")
    func offline() async throws {
        await app.go(to: .edited)
        await app.mac.set { $0.downloadFailure = .offline }
        let edit = try await app.edit(upgrade: true), note = OpenCoreNote(edit.openCore)
        #expect(note?.kind == .problem)
        #expect(note?.text == "ocvalidate 1.0.9 could not be downloaded, so your files cannot be checked. There is no internet connection. Connect this Mac to the internet and try again.")
        #expect(note?.action == .tryAgain)
        #expect(ProgressStep.checks(edit).last?.title == "ocvalidate 1.0.9")
    }
}

@MainActor
@Suite("T10.15 Drivers and boot menu files on the Edit screen")
struct UpgradeListTests {
    let app: TestApp
    init() async { app = await .withWholeUpgrade() }

    private func drivers(_ edit: PreparedEdit) -> [String] {
        ChangeList(edit).groups.first { $0.title == "Drivers" }?.rows.map { "\($0.name) \($0.onEFI) \($0.inFolder) \($0.result) \($0.tone)" } ?? []
    }

    @Test("Everything fits: the same colors as for any other change")
    func success() async throws {
        let edit = try await app.edit(upgrade: true), list = ChangeList(edit)
        #expect(edit.report.passed)
        #expect(drivers(edit) == ["HfsPlus.efi Present Present Unchanged neutral", "OpenCanopy.efi 1.0.7 1.0.9 Update change", "OpenRuntime.efi 1.0.7 1.0.9 Update change"])
        #expect(list.groups.map(\.title) == ["Drivers", "Resources", "Kexts"])
        let file = try #require(list.groups[1].rows.first)
        #expect([file.name, file.subfolder, file.onEFI, file.inFolder, file.result] == ["CapsLock.icns", "Image/Acidanthera/GoldenGate", "–", "Present", "Add"])
        #expect(list.groups[1].count == "1 file")
        #expect(list.groups.flatMap { $0.title == "Resources" ? [] : $0.rows }.allSatisfy { $0.subfolder == nil })
        #expect(list.resourcesNote == nil)
        let checks = ProgressStep.checks(edit)
        #expect(checks.count == Check.allCases.count)
        #expect(checks.contains(ProgressStep("Boot menu files", .done)))
        #expect(checks.allSatisfy { $0.state == .done })
    }

    /// The person must see at once whether this is an upgrade or a mistake.
    @Test("A wrong driver says what is wrong with it, also one that stays on the EFI")
    func wrongDrivers() async throws {
        await app.mac.set { $0.folderFiles[runtime] = "ff"; $0.folderFiles[canopy] = nil }
        let edit = try await app.edit(upgrade: true)
        #expect(drivers(edit).suffix(2) == ["OpenCanopy.efi 1.0.7 – Wrong version problem", "OpenRuntime.efi 1.0.7 Unofficial Unofficial problem"])
        #expect(ChangeList(edit).groups.first?.summary == "2 problems")
        #expect(ProgressStep.checks(edit).contains(ProgressStep("Drivers match OpenCore", detail: "2 problems", .failed)))
    }

    @Test("Without an upgrade only OpenRuntime.efi is a problem, the others are warnings")
    func keep() async throws {
        let edit = try await app.edit()
        #expect(drivers(edit).suffix(2) == ["OpenCanopy.efi 1.0.7 1.0.9 Update change", "OpenRuntime.efi 1.0.7 1.0.9 Wrong version problem"])
        #expect(ProgressStep.checks(edit).contains(ProgressStep("Drivers match OpenCore", detail: "1 problem, 1 warning", .failed)))

        await app.mac.set { $0.folderFiles[runtime] = "b7"; $0.folderFiles[canopy] = "ff" }
        await app.model.reload()
        let second = try #require(app.editing?.edit)
        #expect(drivers(second).suffix(2) == ["OpenCanopy.efi 1.0.7 Unofficial Update change", "OpenRuntime.efi 1.0.7 1.0.7 Unchanged neutral"])
        #expect(ProgressStep.checks(second).contains(ProgressStep("Drivers match OpenCore", detail: "1 warning", .warning)))
        #expect(!ProgressStep.checks(second).contains { $0.title == "Boot menu files" })
        #expect(app.model.canReview)
    }

    @Test("A driver that is also empty says how many problems it has")
    func otherProblems() async throws {
        await app.mac.set { $0.folderFiles[runtime] = "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855" }
        #expect(drivers(try await app.edit(upgrade: true)).last == "OpenRuntime.efi 1.0.7 Unofficial 2 problems problem")
    }

    @Test("A boot menu file that is nowhere is a line of its own")
    func missingFile() async throws {
        await app.mac.set { $0.folderFiles["\(set)CapsLock.icns"] = nil }
        let edit = try await app.edit(upgrade: true), group = try #require(ChangeList(edit).groups.first { $0.title == "Resources" })
        #expect(group.rows.map { [$0.name, $0.subfolder, $0.onEFI, $0.inFolder, $0.result] } == [["CapsLock.icns", "Image/Acidanthera/GoldenGate", "–", "–", "Missing"]])
        #expect(group.tone == .problem)
        #expect(ChangeList(edit).startsOpen(group))
        #expect(ProgressStep.checks(edit).contains(ProgressStep("Boot menu files", detail: "1 problem", .failed)))
        #expect(ChangeList(edit).config?.tone == .change, "it has nothing to do with config.plist")
    }

    @Test("Pictures that stay as they are on the EFI are named")
    func keptPictures() async throws {
        await app.mac.set { $0.folderFiles["\(set)Cursor.icns"] = "2" }
        let one = ChangeList(try await app.edit(upgrade: true))
        #expect(one.resourcesNote == "1 file in Resources differs from your folder. The one on the EFI is kept: Cursor.icns")
        await app.mac.set { $0.folderFiles["\(set)Selector.icns"] = "2" }
        await app.model.reload()
        let two = ChangeList(try #require(app.editing?.edit))
        #expect(two.resourcesNote == "2 files in Resources differ from your folder. The ones on the EFI are kept: Cursor.icns, Selector.icns")
    }
}

@MainActor
@Suite("T10.15 Reviewing and writing an upgrade, and its log")
struct UpgradeReviewTests {
    let app: TestApp
    init() async { app = await .withWholeUpgrade() }

    private func review() throws -> AppModel.Review {
        app.model.review()
        guard case .reviewing(let review) = app.model.screen else { throw FakeMac.Failure() }
        return review
    }

    @Test("It says that nothing proves that the Mac starts, and what the way back is")
    func notes() async throws {
        _ = try await app.edit(upgrade: true)
        let review = try review()
        #expect(review.startNote == Note(
            title: "Try it on a USB drive first", details: "BaoEFI cannot tell whether this Mac starts with OpenCore 1.0.9, or whether your kexts work with it."))
        #expect(review.backupNote == Note(title: "The backup has OpenCore 1.0.7", details: "If this Mac does not start, start from your rescue USB and restore it."))
    }

    @Test("On a USB drive there is no point in trying another one first")
    func usb() async throws {
        await app.go(to: .start)
        app.model.select(EFIPartition.usb.id)
        await app.model.copy()
        await app.model.continueToEdit()
        await app.model.chooseFolder(TestApp.folder)
        await app.model.chooseOpenCore(from: .folder)
        let review = try review()
        #expect(review.startNote?.title == "Try it before you rely on it")
        #expect(review.startNote?.details.starts(with: "BaoEFI cannot tell whether this Mac starts with OpenCore 1.0.9") == true)
    }

    @Test("Another build is named, and without a change there is nothing to warn of")
    func otherBuild() async throws {
        await app.mac.set { $0.folderFiles.merge(["OpenCore.efi": "a1", runtime: "b1", canopy: "c1"]) { $1 } }
        _ = try await app.edit(upgrade: true)
        let changed = try review()
        #expect(changed.startNote?.details.contains("OpenCore 1.0.7 DEBUG,") == true)
        #expect(changed.backupNote?.title == "The backup has OpenCore 1.0.7 RELEASE")
        app.model.backToEdit()
        await app.mac.set { $0.folderFiles.merge(["OpenCore.efi": "a7", runtime: "b7", canopy: "c7"]) { $1 } }
        await app.model.reload()
        let same = try review()
        #expect(same.openCoreText == "1.0.7, not changed")
        #expect(same.startNote == nil && same.backupNote == nil)
    }

    @Test("The drive gets its new version only if the write was verified", arguments: [
        (WriteOutcome.written, "1.0.9"), (.rolledBack, "1.0.7"), (.damaged, "1.0.7"), (.notWritten(.changed), "1.0.7"), (.notWritten(.cancelled), "1.0.7"),
    ])
    func driveName(outcome: WriteOutcome, version: String) async throws {
        _ = try await app.edit(upgrade: true)
        _ = try review()
        await app.mac.set { $0.outcome = outcome }
        await app.model.write()
        #expect(app.model.openCore[EFIPartition.ssd.id]?.version == OpenCoreVersion(version))
    }

    @Test("The log names both versions and every warning")
    func log() async throws {
        await app.go(to: .edited)
        #expect(app.log.last { $0.area == .edit }?.details.contains("OpenCore.efi: kept, the folder has 1.0.9 RELEASE") == true)
        #expect(app.log.last { $0.area == .checks }?.details.contains { $0.contains("OpenCanopy.efi is from 1.0.9") } == true, "warnings next to a problem")

        await app.mac.set { $0.config = ConfigDeclarations(kexts: $0.config.kexts, drivers: $0.config.drivers, picker: .init(mode: "External", variant: "Default", uiScale: 0)) }
        await app.model.chooseOpenCore(from: .folder)
        #expect(app.log.last { $0.area == .edit }?.details.contains("OpenCore: 1.0.7 RELEASE → 1.0.9 RELEASE") == true)
        #expect(app.log.last { $0.area == .edit }?.details.contains("Update OpenCore.efi") == true)
        let checks = try #require(app.log.last { $0.area == .checks })
        #expect(checks.level == .warning)
        #expect(checks.text == "All checks passed, 1 warning")
        #expect(checks.details.contains { $0.contains("OpenCanopy 1.0.9 may also need") })

        _ = try review()
        await app.model.write()
        #expect(app.log.first { $0.area == .write }?.details == ["OpenCore: 1.0.7 RELEASE → 1.0.9 RELEASE"])
    }

    @Test("Why ocvalidate could not run is in the log")
    func offline() async throws {
        await app.go(to: .edited)
        await app.mac.set { $0.downloadFailure = .offline }
        await app.model.chooseOpenCore(from: .folder)
        let checks = try #require(app.log.last { $0.area == .checks })
        #expect(checks.details.contains("Could not run: ocvalidate 1.0.9"))
        #expect(checks.details.contains("There is no internet connection. Connect this Mac to the internet and try again."))
    }
}

private extension OpenCoreIdentification {
    var version: OpenCoreVersion? { if case .identified(let build) = self { build.version } else { nil } }
}
