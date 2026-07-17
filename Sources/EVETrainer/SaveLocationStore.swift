import Foundation

@MainActor
struct SaveLocationStore {
    private let defaults: UserDefaults
    private let bookmarkKey = "selectedSaveBookmark"
    private let pathKey = "selectedSavePath"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var hasStoredLocation: Bool {
        defaults.data(forKey: bookmarkKey) != nil || defaults.string(forKey: pathKey) != nil
    }

    func resolvedURL() -> URL? {
        if let bookmark = defaults.data(forKey: bookmarkKey) {
            var stale = false
            if let url = try? URL(
                resolvingBookmarkData: bookmark,
                options: [.withSecurityScope],
                relativeTo: nil,
                bookmarkDataIsStale: &stale
            ) {
                if stale { try? remember(url) }
                return url
            }
        }
        guard let path = defaults.string(forKey: pathKey) else { return nil }
        return URL(fileURLWithPath: path)
    }

    func remember(_ url: URL) throws {
        let standardized = url.standardizedFileURL
        defaults.set(standardized.path, forKey: pathKey)
        if let bookmark = try? standardized.bookmarkData(
            options: [.withSecurityScope],
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        ) {
            defaults.set(bookmark, forKey: bookmarkKey)
        }
    }

    func clear() {
        defaults.removeObject(forKey: bookmarkKey)
        defaults.removeObject(forKey: pathKey)
    }
}
