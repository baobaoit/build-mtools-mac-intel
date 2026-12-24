import EFISafeDomain
import Testing

@Suite("T1.2 OpenCore version")
struct ReleaseCatalogTests {
    static let v107 = OpenCoreVersion("1.0.7")!
    static let v108 = OpenCoreVersion("1.0.8")!
    let catalog = ReleaseCatalog([
        .init(version: v107, type: .release, openCore: FileDigest("a7"), openRuntime: FileDigest("r1")),
        .init(version: v108, type: .release, openCore: FileDigest("a8"), openRuntime: FileDigest("r1")),
        .init(version: v108, type: .debug, openCore: FileDigest("d8"), openRuntime: FileDigest("r2")),
    ])

    @Test("Reads a version", arguments: [("1.0.8", "1.0.8"), ("0.6.7", "0.6.7")])
    func parsing(text: String, expected: String) {
        #expect(OpenCoreVersion(text)?.description == expected)
    }

    @Test("Rejects anything that is not a version", arguments: ["", "1.0", "1.0.8.1", "1.0.x", "v1.0.8", "1..8", "-1.0.8"])
    func badVersions(text: String) {
        #expect(OpenCoreVersion(text) == nil)
    }

    @Test("Versions are ordered by number")
    func ordering() {
        #expect(OpenCoreVersion("0.9.9")! < OpenCoreVersion("1.0.0")!)
        #expect(Self.v107 < Self.v108)
        #expect(!(Self.v108 < Self.v108))
    }

    @Test("A known OpenCore.efi tells the version and build type")
    func known() {
        #expect(catalog.identify(FileDigest("a8")) == .identified(.init(version: Self.v108, type: .release)))
        #expect(catalog.identify(FileDigest("D8")) == .identified(.init(version: Self.v108, type: .debug)))
    }

    @Test("An unknown OpenCore.efi is not recognized")
    func unknown() {
        #expect(catalog.identify(FileDigest("ff")) == .notRecognized)
    }

    @Test("No OpenCore.efi means OpenCore is not installed")
    func missing() {
        #expect(catalog.identify(nil) == .notInstalled)
    }

    @Test("Adding a new release makes it recognizable")
    func newRelease() {
        let v109 = OpenCoreVersion("1.0.9")!
        let updated = catalog.adding([.init(version: v109, type: .release, openCore: FileDigest("a9"), openRuntime: FileDigest("r3"))])
        #expect(updated.identify(FileDigest("a9")) == .identified(.init(version: v109, type: .release)))
        #expect(updated.identify(FileDigest("a8")) != .notRecognized)
        #expect(updated.newestVersion == v109)
    }
}
