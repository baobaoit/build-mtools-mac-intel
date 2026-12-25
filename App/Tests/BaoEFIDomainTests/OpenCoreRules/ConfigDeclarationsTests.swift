import BaoEFIDomain
import Testing

@Suite("T1.4 What config.plist declares")
struct ConfigDeclarationsTests {
    @Test("A kext is declared by its own entry, whatever the letter case")
    func ownEntry() {
        let config = ConfigDeclarations(kexts: [kext("Lilu.kext")])
        #expect(config.kextUse(of: EFIPath("lilu.kext")) == .enabled)
        #expect(config.kextUse(of: EFIPath("Other.kext")) == .notDeclared)
    }

    @Test("A kext is declared when only one of its PlugIns is")
    func plugIn() {
        let config = ConfigDeclarations(kexts: [kext("VoodooPS2.kext/Contents/PlugIns/Keyboard.kext")])
        #expect(config.kextUse(of: EFIPath("VoodooPS2.kext")) == .enabled)
    }

    @Test("One enabled entry is enough for the whole kext to be in use")
    func mixed() {
        let plugIn = "VoodooPS2.kext/Contents/PlugIns/Mouse.kext"
        #expect(ConfigDeclarations(kexts: [kext("VoodooPS2.kext"), kext(plugIn, enabled: false)]).kextUse(of: EFIPath("VoodooPS2.kext")) == .enabled)
        #expect(ConfigDeclarations(kexts: [kext("VoodooPS2.kext", enabled: false), kext(plugIn, enabled: false)]).kextUse(of: EFIPath("VoodooPS2.kext")) == .disabled)
    }

    @Test("A kext may sit in a subfolder")
    func subfolder() {
        let config = ConfigDeclarations(kexts: [kext("Wireless/Airport.kext/Contents/PlugIns/A.kext")])
        #expect(config.kextUse(of: EFIPath("Wireless/Airport.kext")) == .enabled)
    }
}

@Suite("Files of a folder")
struct FileTreeTests {
    @Test("Replacing the contents of a file changes nothing else, and adds no file")
    func replacing() throws {
        let files = try tree(["config.plist": "1", "a": "2", "Kexts/A.kext/": ""])
        #expect(try files.replacing(EFIPath("CONFIG.plist"), with: FileDigest("9")) == tree(["config.plist": "9", "a": "2", "Kexts/A.kext/": ""]))
        #expect(files.replacing(EFIPath("b"), with: FileDigest("9")) == files)
    }

    @Test("Hidden files are left out")
    func hidden() throws {
        let files = try tree(["Kexts/Lilu.kext/a": "1", "Kexts/._Lilu.kext": "2", "Kexts/Lilu.kext/.DS_Store": "3"])
        #expect(files.paths == [EFIPath("Kexts/Lilu.kext/a")])
    }

    @Test("Two names that FAT cannot tell apart are refused")
    func clash() {
        #expect(throws: FileTree.NameClash(EFIPath("Kexts/lilu.kext/a"))) {
            try FileTree(files: [(EFIPath("Kexts/Lilu.kext/a"), FileDigest("1")), (EFIPath("Kexts/lilu.kext/a"), FileDigest("2"))])
        }
    }
}
