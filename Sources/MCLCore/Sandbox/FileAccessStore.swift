import Foundation
import os

/// Security-scoped bookmarks, behind a port so the store is testable.
public protocol BookmarkCoder: Sendable {
    func bookmark(for url: URL) throws -> Data
    func resolve(_ data: Data) throws -> (url: URL, isStale: Bool)
    /// Opens access to a resolved URL for the rest of the process's life.
    func startAccessing(_ url: URL) -> Bool
}

/// The app-scoped bookmarks of the sandbox (`com.apple.security.files.bookmarks.app-scope`).
public struct SecurityScopedBookmarkCoder: BookmarkCoder {
    public init() {}

    public func bookmark(for url: URL) throws -> Data {
        try url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
    }

    public func resolve(_ data: Data) throws -> (url: URL, isStale: Bool) {
        var stale = false
        let url = try URL(resolvingBookmarkData: data, options: [.withSecurityScope, .withoutUI], relativeTo: nil,
                          bookmarkDataIsStale: &stale)
        return (url, stale)
    }

    public func startAccessing(_ url: URL) -> Bool {
        url.startAccessingSecurityScopedResource()
    }
}

/// Where the bookmarks are kept: the user defaults in the app, memory in tests.
public protocol BookmarkStorage: Sendable {
    func bookmarks() -> [String: Data]
    func setBookmarks(_ value: [String: Data])
    func dataDirectory() -> String?
    func setDataDirectory(_ path: String?)
}

public struct UserDefaultsBookmarkStorage: BookmarkStorage {
    static let bookmarksKey = "MCLFileBookmarks"
    static let dataDirectoryKey = "MCLDataDirectory"

    public init() {}

    public func bookmarks() -> [String: Data] {
        (UserDefaults.standard.dictionary(forKey: Self.bookmarksKey) as? [String: Data]) ?? [:]
    }

    public func setBookmarks(_ value: [String: Data]) {
        UserDefaults.standard.set(value, forKey: Self.bookmarksKey)
    }

    public func dataDirectory() -> String? {
        UserDefaults.standard.string(forKey: Self.dataDirectoryKey)
    }

    public func setDataDirectory(_ path: String?) {
        UserDefaults.standard.set(path, forKey: Self.dataDirectoryKey)
    }
}

/// The files and folders the user picked, kept accessible across launches of the sandboxed app. The settings keep
/// plain paths; this store holds one bookmark per picked path and opens all of them at start, so those paths keep
/// working. Outside the sandbox it does nothing.
public final class FileAccessStore: Sendable {

    public static let shared = FileAccessStore(features: .current, coder: SecurityScopedBookmarkCoder(),
                                               storage: UserDefaultsBookmarkStorage())

    private let features: PlatformFeatures
    private let coder: any BookmarkCoder
    private let storage: any BookmarkStorage
    private let lock = OSAllocatedUnfairLock()

    public init(features: PlatformFeatures, coder: any BookmarkCoder, storage: any BookmarkStorage) {
        self.features = features
        self.coder = coder
        self.storage = storage
    }

    /// Keeps the access to `url`, a file or folder just picked in an open or save panel. A file that does not exist
    /// yet cannot be bookmarked: call it again once the file is written.
    public func remember(_ url: URL) {
        guard features.isSandboxed, let data = try? coder.bookmark(for: url) else { return }
        lock.withLock {
            var all: [String: Data] = storage.bookmarks()
            all[url.path] = data
            storage.setBookmarks(all)
        }
    }

    /// Opens the access to everything remembered (at start, before any file is read). A bookmark that does not
    /// resolve now (an unplugged disk) is kept for a later start. Returns the number opened.
    @discardableResult
    public func restore() -> Int {
        guard features.isSandboxed else { return 0 }
        return lock.withLock {
            var all: [String: Data] = storage.bookmarks()
            var changed = false
            var opened = 0
            for (path, data) in all {
                guard let resolved = try? coder.resolve(data), coder.startAccessing(resolved.url) else { continue }
                opened += 1
                if resolved.isStale, let fresh = try? coder.bookmark(for: resolved.url) {
                    all[path] = fresh
                    changed = true
                }
            }
            if changed {
                storage.setBookmarks(all)
            }
            return opened
        }
    }

    // MARK: - the data folder

    /// The data folder chosen for this and the following starts (`nil` = the default one). The path is remembered
    /// with its bookmark.
    public var chosenDataDirectory: String? {
        features.isSandboxed ? storage.dataDirectory() : nil
    }

    /// Sets (or with `nil` clears) the data folder of the following starts.
    public func chooseDataDirectory(_ url: URL?) {
        guard features.isSandboxed else { return }
        if let url {
            remember(url)
        }
        storage.setDataDirectory(url?.path)
    }

    /// The chosen data folder when it can be used now (a directory the app may write into), and the one that was
    /// chosen but cannot (to tell the user). Call after `restore`.
    public func usableDataDirectory() -> (use: URL?, unavailable: String?) {
        guard let path = chosenDataDirectory else { return (nil, nil) }
        var isDirectory: ObjCBool = false
        let usable: Bool = FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory)
            && isDirectory.boolValue && FileManager.default.isWritableFile(atPath: path)
        return usable ? (URL(fileURLWithPath: path, isDirectory: true), nil) : (nil, path)
    }
}
