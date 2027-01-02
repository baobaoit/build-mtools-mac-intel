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
