import BaoEFIDomain
import Foundation

/// The files of the prepared folder that only an upgrade may copy. Whatever is wrong with them, the rest of the folder can still be used.
struct UpgradeFiles {
    static let openCoreFile = EFIPath("OpenCore.efi"), resources = EFIPath("Resources")
    /// The parts of `Resources` that the graphical boot menu uses.
    private static let parts = [EFIPath("Font"), EFIPath("Image"), EFIPath("Label")]

    private enum OpenCore {
        case none
        case file(URL)
        case unusable(UnusableFile.Reason)
    }

    private var openCore = OpenCore.none
    private var resources: [FileListing] = []
    /// The first one, in the order of the parts.
    private(set) var resourcesProblem: UnusableFile?

    init(in folder: URL) {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        func places(of path: EFIPath) -> [URL] { names.filter { EFIPath($0) == path }.map { folder.appending(path: $0) } }

        let openCores = places(of: Self.openCoreFile)
        guard let file = openCores.first else { return }
        if openCores.count > 1 {
            openCore = .unusable(.nameClash)
        } else if let problem = Self.problem(withOpenCore: file) {
            openCore = .unusable(problem)
        } else {
            openCore = .file(file)
            readResources(places(of: Self.resources))
        }
    }

    private static func type(of file: URL) -> FileAttributeType? {
        try? FileManager.default.attributesOfItem(atPath: file.path)[.type] as? FileAttributeType
    }

    private static func problem(withOpenCore file: URL) -> UnusableFile.Reason? {
        switch type(of: file) {
        case nil: return .unreadable
        case .typeSymbolicLink?: return .link
        case .typeRegular?:
            guard let data = try? Data(contentsOf: file) else { return .unreadable }
            return data.isEmpty ? .empty : FileFormat.efi.isDamaged(data) ? .damaged : nil
        default: return .damaged
        }
    }

    private mutating func readResources(_ places: [URL]) {
        guard let root = places.first else { return }
        guard places.count == 1 else { return report(EFIPath(""), .nameClash) }
        // Listing a folder would follow a link.
        guard Self.type(of: root) != .typeSymbolicLink else { return report(EFIPath(""), .link) }
        for part in Self.parts {
            do {
                let listing = try FileListing(of: root) { EFIPath($0) == part }
                var seen: Set<EFIPath> = []
                if let twice = listing.files.first(where: { !seen.insert(EFIPath($0)).inserted }) {
                    report(EFIPath(twice), .nameClash)
                } else if let closed = listing.files.first(where: { (try? FileHandle(forReadingFrom: listing.url(of: $0))) == nil }) {
                    report(EFIPath(closed), .unreadable)
                } else {
                    resources.append(listing)
                }
            } catch let error as FileListing.UnsupportedFile {
                report(EFIPath(error.path), .link)
            } catch {
                report(part, .unreadable)
            }
        }
    }

    private mutating func report(_ path: EFIPath, _ reason: UnusableFile.Reason) {
        if resourcesProblem == nil { resourcesProblem = UnusableFile(Self.resources / path, reason) }
    }

    /// The digests of the files that can be used.
    func digests() async -> (openCore: FolderOpenCore, files: [EFIPath: FileDigest], resourcesProblem: UnusableFile?) {
        switch openCore {
        case .none: return (.none, [:], nil)
        case .unusable(let reason): return (.unusable(reason), [:], nil)
        case .file(let file):
            guard let openCore = await digest(ofFile: file) else { return (.unusable(.unreadable), [:], nil) }
            var files = [Self.openCoreFile: openCore], problem = resourcesProblem
            for listing in resources {
                do {
                    for (path, digest) in try await listing.digests() { files[Self.resources / EFIPath(path)] = digest }
                } catch {
                    // It could be read a moment ago.
                    problem = problem ?? UnusableFile(Self.resources, .unreadable)
                }
            }
            return (.file(openCore), files, problem)
        }
    }
}
