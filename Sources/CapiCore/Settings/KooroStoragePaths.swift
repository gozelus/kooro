import Foundation
import os

/// Resolves Kooro's canonical user-data directories (`~/.kooro` and `~/Library/Application Support/Kooro`)
/// and performs a one-time non-destructive migration copy from legacy `Capi` locations on first launch.
public enum KooroStoragePaths {
    private static let didMigrateHomeLock = OSAllocatedUnfairLock(initialState: false)
    private static let didMigrateAppSupportLock = OSAllocatedUnfairLock(initialState: false)

    /// User-facing dot directory (`~/.kooro`), lazily copying `~/.capi` if present and `~/.kooro` does not yet exist.
    public static var homeDotDirectory: URL {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let kooroURL = home.appendingPathComponent(".kooro", isDirectory: true)
        didMigrateHomeLock.withLock { migrated in
            guard !migrated else { return }
            migrated = true
            let fm = FileManager.default
            let legacyURL = home.appendingPathComponent(".capi", isDirectory: true)
            if !fm.fileExists(atPath: kooroURL.path), fm.fileExists(atPath: legacyURL.path) {
                try? fm.copyItem(at: legacyURL, to: kooroURL)
            }
        }
        return kooroURL
    }

    /// Application Support directory (`~/Library/Application Support/Kooro`), lazily copying `.../Capi` if needed.
    public static var appSupportDirectory: URL {
        let baseSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        let kooroURL = baseSupport.appendingPathComponent("Kooro", isDirectory: true)
        didMigrateAppSupportLock.withLock { migrated in
            guard !migrated else { return }
            migrated = true
            let fm = FileManager.default
            let legacyURL = baseSupport.appendingPathComponent("Capi", isDirectory: true)
            if !fm.fileExists(atPath: kooroURL.path), fm.fileExists(atPath: legacyURL.path) {
                try? fm.copyItem(at: legacyURL, to: kooroURL)
            }
        }
        return kooroURL
    }
}
