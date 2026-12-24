import BaoEFIApplication
import Foundation

public struct StoredPreferences: Preferences {
    private static let folderKey = "PreparedFolder"
    private let suite: String?

    /// - Parameter suite: nil for the settings of this app.
    public init(suite: String? = nil) {
        self.suite = suite
    }

    private var defaults: UserDefaults { suite.flatMap(UserDefaults.init(suiteName:)) ?? .standard }

    public func folder() async -> FolderPath? {
        defaults.string(forKey: Self.folderKey).map(FolderPath.init)
    }

    public func remember(_ folder: FolderPath) async {
        defaults.set(folder.path, forKey: Self.folderKey)
    }
}
