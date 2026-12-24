import EFISafeDomain
import Testing

@Suite("T1.3 File names on the EFI partition")
struct EFIPathTests {
    @Test("Names that differ only in letter case are the same file")
    func caseInsensitive() {
        #expect(EFIPath("Kexts/Lilu.kext") == EFIPath("KEXTS/lilu.KEXT"))
        #expect(Set([EFIPath("Lilu.kext"), EFIPath("lilu.kext")]).count == 1)
    }

    @Test("The original spelling is kept for display")
    func display() {
        #expect(EFIPath("Kexts/Lilu.kext").description == "Kexts/Lilu.kext")
    }

    @Test("Both kinds of slashes separate folders, extra ones are ignored")
    func separators() {
        #expect(EFIPath(#"ACPI\SSDT-EC.aml"#) == EFIPath("ACPI/SSDT-EC.aml"))
        #expect(EFIPath("/ACPI//SSDT-EC.aml/") == EFIPath("ACPI/SSDT-EC.aml"))
    }

    @Test("macOS housekeeping files are hidden", arguments: [".DS_Store", "Kexts/._Lilu.kext", "Kexts/.Trashes/a"])
    func hidden(path: String) {
        #expect(EFIPath(path).isHidden)
    }

    @Test("Ordinary files are not hidden", arguments: ["config.plist", "Kexts/Lilu.kext/Contents/Info.plist"])
    func visible(path: String) {
        #expect(!EFIPath(path).isHidden)
    }

    @Test("Paths can be joined and taken apart")
    func parts() {
        let path = EFIPath("Kexts") / EFIPath("A.kext/Contents")
        #expect(path == EFIPath("Kexts/A.kext/Contents"))
        #expect(path.first == EFIPath("Kexts"))
        #expect(path.name == "Contents")
        #expect(path.isInside(EFIPath("kexts/a.kext")))
        #expect(!EFIPath("Kexts/AB.kext").isInside(EFIPath("Kexts/A")))
        #expect(!path.isInside(path))
    }
}
