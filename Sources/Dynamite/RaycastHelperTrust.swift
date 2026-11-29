import Darwin
import Foundation
import Security

/// Dynamite runs the Raycast keyboard-brightness extension's helper as a child
/// process, which inherits Dynamite's privacy permissions. Its path is
/// writable by any process running as the user, and the helper is only ad-hoc
/// signed, so no developer identity can be required. Instead:
/// - the file and its folders must belong to the user and not be writable by others;
/// - its code signature must be intact;
/// - its code-directory hash is pinned on first use. A different helper (an
///   extension update or a swapped file) is not run until the user trusts it
///   in Settings. Until then keyboard brightness uses the built-in path.
enum RaycastHelperTrust {
    enum Status: Equatable { case absent, trusted, changed, unsafe }

    static var url: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config/raycast/extensions/keyboard-brightness/assets/keyboard")
    }
    static let defaultsKey = "integrations.raycastKeyboardHelper.cdhash"

    /// Cheap identity of a verified file. Any change requires full re-verification.
    struct Stamp: Equatable {
        let device: Int32
        let inode: UInt64
        let size: Int64
        let seconds: Int
        let nanoseconds: Int
    }

    /// A regular, user-owned executable that nobody else can modify, in folders
    /// nobody else can modify. Symlinked folders such as a dotfiles-managed
    /// `~/.config` are allowed; the helper itself must not be a link.
    static func stamp(_ url: URL) -> Stamp? {
        var info = stat()
        guard lstat(url.path, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG, info.st_uid == getuid(),
              info.st_mode & (S_IWGRP | S_IWOTH) == 0, info.st_mode & S_IXUSR != 0 else { return nil }
        let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path
        var folder = url.deletingLastPathComponent().standardizedFileURL
        while folder.path.hasPrefix(home) && folder.path.count >= home.count {
            var parent = stat()
            guard stat(folder.path, &parent) == 0, parent.st_uid == getuid(),
                  parent.st_mode & (S_IWGRP | S_IWOTH) == 0 else { return nil }
            if folder.path == home { break }
            folder = folder.deletingLastPathComponent()
        }
        return Stamp(device: info.st_dev, inode: info.st_ino, size: info.st_size,
                     seconds: info.st_mtimespec.tv_sec, nanoseconds: info.st_mtimespec.tv_nsec)
    }

    /// The code-directory hash of an intact signature (ad-hoc is accepted).
    static func codeHash(_ url: URL) -> Data? {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess, let code,
              SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSStrictValidate), nil) == errSecSuccess else { return nil }
        var info: CFDictionary?
        guard SecCodeCopySigningInformation(code, [], &info) == errSecSuccess,
              let values = info as? [String: Any] else { return nil }
        return values[kSecCodeInfoUnique as String] as? Data
    }

    /// Pins the first helper seen. Later helpers must match the pin.
    static func status(at url: URL = url, defaults: UserDefaults = .standard) -> Status {
        guard FileManager.default.fileExists(atPath: url.path) else { return .absent }
        guard stamp(url) != nil, let hash = codeHash(url) else { return .unsafe }
        guard let pinned = defaults.data(forKey: defaultsKey) else {
            defaults.set(hash, forKey: defaultsKey)
            return .trusted
        }
        return pinned == hash ? .trusted : .changed
    }

    /// The user reviewed a changed helper and chose to use it.
    @discardableResult
    static func trustCurrent(at url: URL = url, defaults: UserDefaults = .standard) -> Bool {
        guard stamp(url) != nil, let hash = codeHash(url) else { return false }
        defaults.set(hash, forKey: defaultsKey)
        return true
    }
}
