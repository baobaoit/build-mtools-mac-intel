import BaoEFIApplication
import BaoEFIDomain
import Foundation

/// Reads the person's own folder. It never writes there.
public struct FolderReader: PreparedFolderReader {
    private struct UnknownStructure: Error {}

    static let configFile = EFIPath("config.plist")
    /// The parts of the folder that the app can copy.
    static let parts = [configFile, EFIPath("ACPI"), EFIPath("Drivers"), EFIPath("Kexts")]

    public init() {}

    public func read(_ folder: FolderPath) async throws(UnreadableFolder) -> PreparedFolder {
        do {
            let listing = try FileListing(of: URL(filePath: folder.path)) { Self.parts.contains(EFIPath($0)) }
            guard let config = listing.files.first(where: { EFIPath($0) == Self.configFile }) else { throw UnreadableFolder(.noConfigPlist) }
            let data = try Data(contentsOf: listing.url(of: config))
            guard !data.isEmpty else { throw UnreadableFolder(.problem(.emptyFile(Self.configFile))) }
            let declarations = try Self.declarations(in: data), configFile = try await ConfigFile(data)
            // The file may be saved again meanwhile, so its digest must not come from another read.
            let files = try await listing.tree().replacing(Self.configFile, with: configFile.digest)
            let upgrade = await UpgradeFiles(in: listing.root).digests()
            return PreparedFolder(
                files: files, config: declarations, configFile: configFile, kextVersions: listing.kextVersions(),
                openCore: upgrade.openCore, upgradeFiles: upgrade.files, resourcesProblem: upgrade.resourcesProblem
            )
        } catch let error as UnreadableFolder {
            throw error
        } catch let error as FileTree.NameClash {
            throw UnreadableFolder(.problem(.nameClash(error.path)))
        } catch let error as FileListing.UnsupportedFile {
            throw UnreadableFolder(.problem(.damagedFile(EFIPath(error.path))))
        } catch is UnknownStructure {
            throw UnreadableFolder(.problem(.damagedFile(Self.configFile)))
        } catch {
            throw UnreadableFolder(.noConfigPlist)
        }
    }

    /// Anything unexpected is an error. Read as an empty list, it would remove every kext from the EFI.
    public static func declarations(in data: Data) throws -> ConfigDeclarations {
        guard let root = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let security = (root["Misc"] as? [String: Any])?["Security"] as? [String: Any] else { throw UnknownStructure() }

        func entries(_ section: String, _ list: String) throws -> [Any] {
            guard let entries = (root[section] as? [String: Any])?[list] as? [Any] else { throw UnknownStructure() }
            return entries
        }
        func files(_ section: String, _ list: String) throws -> [ConfigDeclarations.File] {
            try entries(section, list).map { entry in
                // Before OpenCore 0.7.3, drivers were plain texts and # turned them off.
                if let text = entry as? String { return .init(path: EFIPath(text.hasPrefix("#") ? String(text.dropFirst()) : text), isEnabled: !text.hasPrefix("#")) }
                guard let entry = entry as? [String: Any], let path = entry["Path"] as? String else { throw UnknownStructure() }
                return .init(path: EFIPath(path), isEnabled: isEnabled(entry), lacksHideVerbose: list == "Drivers" && entry["HideVerbose"] == nil)
            }
        }
        func isEnabled(_ entry: [String: Any]) -> Bool { entry["Enabled"] as? Bool ?? false }

        let kexts = try entries("Kernel", "Add").map { entry in
            guard let entry = entry as? [String: Any], let bundle = entry["BundlePath"] as? String, let infoPlist = entry["PlistPath"] as? String else { throw UnknownStructure() }
            let executable = entry["ExecutablePath"] as? String ?? ""
            return ConfigDeclarations.Kext(
                bundle: EFIPath(bundle), executable: executable.isEmpty ? nil : EFIPath(executable), infoPlist: EFIPath(infoPlist), isEnabled: isEnabled(entry)
            )
        }
        return ConfigDeclarations(
            kexts: kexts, acpi: try files("ACPI", "Add"), drivers: try files("UEFI", "Drivers"), tools: try files("Misc", "Tools"),
            // Without this setting, OpenCore requires a vault.
            usesVault: security["Vault"] as? String != "Optional", picker: picker(in: root)
        )
    }

    /// A setting that is missing or has the wrong kind is left to ocvalidate.
    private static func picker(in root: [String: Any]) -> ConfigDeclarations.Picker {
        let boot = (root["Misc"] as? [String: Any])?["Boot"] as? [String: Any], output = (root["UEFI"] as? [String: Any])?["Output"] as? [String: Any]
        return .init(
            mode: (boot?["PickerMode"] as? String)?.withoutOuterSpaces, variant: (boot?["PickerVariant"] as? String)?.withoutOuterSpaces,
            attributes: boot?["PickerAttributes"] as? Int, uiScale: output?["UIScale"] as? Int
        )
    }
}
