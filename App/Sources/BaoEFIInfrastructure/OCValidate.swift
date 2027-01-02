import BaoEFIApplication
import BaoEFIDomain
import Foundation

/// Runs the ocvalidate that belongs to a version of OpenCore.
public struct OCValidate: Validator {
    #if os(macOS)
    private static let name = "ocvalidate"
    #else
    private static let name = "ocvalidate.linux"
    #endif

    private let tools: Toolbox
    private let folders: AppFolders

    public init(tools: Toolbox, folders: AppFolders) {
        self.tools = tools
        self.folders = folders
    }

    // MARK: Installing

    public func isInstalled(for version: OpenCoreVersion) async -> Bool {
        FileManager.default.isExecutableFile(atPath: folders.validator(version).path)
    }

    public func install(for version: OpenCoreVersion) async throws(DownloadFailure) {
        let path = "Utilities/ocvalidate/\(Self.name)"
        let folder = try await ReleaseDownload(tools: tools).release(version, .release, files: [path])
        let new = folder.url.appending(path: path), target = folders.validator(version)
        do {
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: new.path)
            guard try await compatibleVersion(of: new) == version else { throw DownloadFailure.wrongVersion }
            try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            if await isInstalled(for: version) { try FileManager.default.removeItem(at: target) }
            try FileManager.default.moveItem(at: new, to: target)
        } catch let failure as DownloadFailure {
            throw failure
        } catch {
            throw .other("\(error)")
        }
    }

    /// It has no option for this, but says it when it cannot read a file. The exit code means nothing here.
    private func compatibleVersion(of validator: URL) async throws -> OpenCoreVersion? {
        Self.compatibleVersion(in: try await Command(validator.path, ["--version"]).run().output)
    }

    private static func compatibleVersion(in output: String) -> OpenCoreVersion? {
        guard let start = output.range(of: "only compatible with OpenCore version ") else { return nil }
        return OpenCoreVersion(String(output[start.upperBound...].prefix { $0 != "!" && $0 != "\n" }))
    }

    // MARK: Validating

    public func validateConfig(in image: Image, version: OpenCoreVersion) async throws -> [ConfigFinding] {
        let folder = try TemporaryFolder()
        let config = folder.url.appending(path: "config.plist")
        try await Mtools(tools: tools, image: folders.image(image)).extract("EFI/OC/config.plist", to: config)
        return try await validate(config, version: version).map(Self.finding)
    }

    /// The messages of ocvalidate.
    public func validate(_ config: URL, version: OpenCoreVersion) async throws -> [String] {
        let result = try await Command(folders.validator(version).path, [config.path]).run()
        let output = Self.hidingSerials(in: result.output), lines = output.split(separator: "\n").map(String.init)
        // Up to 0.8.0 it does not name its version here. It was the right one when it was installed.
        let named = Self.compatibleVersion(in: output)
        guard named == nil || named == version else { throw ToolFailure(tool: "ocvalidate", exitCode: result.exitCode, message: output) }

        let messages = lines.filter { !$0.hasPrefix("NOTE: ") && !$0.hasPrefix("Completed validating ") && !$0.isErrorCount }
        let passed = result.exitCode == 0 && lines.contains { $0.hasPrefix("Completed validating ") && $0.hasSuffix("No issues found.") }
        // An answer that is neither a pass nor a list of problems must not count as a pass.
        guard passed == messages.isEmpty else { throw ToolFailure(tool: "ocvalidate", exitCode: result.exitCode, message: output) }
        return messages
    }

    /// What a message of `validate` means. One that was cut off stays as it is.
    static func finding(in message: String) -> ConfigFinding {
        if let missing = message.wholeMatch(of: /OCS: Missing key ([^<>]+), context <([^<>]+)>!/) { return .missingKey(String(missing.1), in: String(missing.2)) }
        if let unused = message.wholeMatch(of: /OCS: No schema for ([^<>]+) at \d+ index, context <([^<>]+)>!/) { return .unusedKey(String(unused.1), in: String(unused.2)) }
        return .other(message)
    }

    /// ocvalidate repeats a value that it cannot read, such as `<…> contents, context <MLB>!`. Serial numbers must never be shown.
    private static func hidingSerials(in output: String) -> String {
        // The value can have line breaks. A message ends after 255 characters, so the name of the key may be missing or cut.
        let message = /(OCS: Failed to [^<]*<)(.*?)(?:(>(?: contents| as type [^,]*), context <([^<>]*)>!)|(?=OCS: |Serialisation returns |$))/
            .dotMatchesNewlines()
        return output.replacing(message) { match in
            guard let rest = match.output.3, let key = match.output.4 else { return "\(match.output.1)hidden>\n" }
            return "\(match.output.1)\(keysOfSerials.contains(String(key)) ? "hidden" : String(match.output.2))\(rest)"
        }
    }

    private static let keysOfSerials = Set(DriveKey.allCases.filter { $0.setting == .serials }.map(\.rawValue) + ["BoardSerialNumber", "ChassisSerialNumber"])
}

extension String {
    /// Such as "CheckKernel returns 2 errors!"
    fileprivate var isErrorCount: Bool { contains(" returns ") && (hasSuffix(" error!") || hasSuffix(" errors!")) }
}
