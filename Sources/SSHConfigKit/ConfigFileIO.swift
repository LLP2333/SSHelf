import Foundation

public enum ConfigFileError: LocalizedError {
    case notUTF8(URL)

    public var errorDescription: String? {
        switch self {
        case .notUTF8(let url): "\(url.path) 不是 UTF-8 文本，为避免损坏没有打开它。"
        }
    }
}

public enum ConfigFileIO {
    public static var sshDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".ssh", isDirectory: true)
    }

    public static var mainConfigURL: URL { sshDirectory.appendingPathComponent("config") }

    public static var backupDirectory: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support.appendingPathComponent("SSHelf/Backups", isDirectory: true)
    }

    /// Returns nil text if the file does not exist.
    public static func read(_ url: URL) throws -> (text: String?, modified: Date?) {
        let path = url.resolvingSymlinksInPath().path
        guard FileManager.default.fileExists(atPath: path) else { return (nil, nil) }
        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        guard let text = String(data: data, encoding: .utf8) else { throw ConfigFileError.notUTF8(url) }
        return (text, modificationDate(url))
    }

    public static func modificationDate(_ url: URL) -> Date? {
        let path = url.resolvingSymlinksInPath().path
        return (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date
    }

    /// Writes atomically: backup the current file, write a temp file next to it with the
    /// same permissions (0600 for new files), then rename over the original.
    /// Symlinks are followed so dotfile setups keep working.
    @discardableResult
    public static func write(_ text: String, to url: URL, backupDirectory: URL = backupDirectory) throws -> URL? {
        let fm = FileManager.default
        let target = url.resolvingSymlinksInPath()
        let dir = target.deletingLastPathComponent()

        if !fm.fileExists(atPath: dir.path) {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        }

        var permissions = 0o600
        var backup: URL?
        if fm.fileExists(atPath: target.path) {
            if let p = (try? fm.attributesOfItem(atPath: target.path))?[.posixPermissions] as? Int { permissions = p }
            backup = try makeBackup(of: target, in: backupDirectory)
        }

        let temp = dir.appendingPathComponent(".\(target.lastPathComponent).sshelf-\(UUID().uuidString.prefix(8))")
        guard fm.createFile(atPath: temp.path, contents: Data(text.utf8), attributes: [.posixPermissions: permissions]) else {
            throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: temp.path])
        }
        if rename(temp.path, target.path) != 0 {
            let err = errno
            try? fm.removeItem(at: temp)
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(err), userInfo: [NSFilePathErrorKey: target.path])
        }
        return backup
    }

    private static func makeBackup(of file: URL, in directory: URL, keep: Int = 30) throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        // Keep backups of different files apart: ~/.ssh/config -> "config", others by path.
        let stem = file.path.replacingOccurrences(of: FileManager.default.homeDirectoryForCurrentUser.path, with: "~")
            .replacingOccurrences(of: "/", with: "_")
        var dest = directory.appendingPathComponent("\(stem)-\(formatter.string(from: Date())).bak")
        var n = 1
        while fm.fileExists(atPath: dest.path) {
            n += 1
            dest = directory.appendingPathComponent("\(stem)-\(formatter.string(from: Date()))-\(n).bak")
        }
        try fm.copyItem(at: file, to: dest)
        chmod(dest.path, 0o600)

        let old = (try? fm.contentsOfDirectory(atPath: directory.path))?
            .filter { $0.hasPrefix(stem + "-") }
            .sorted() ?? []
        for name in old.dropLast(keep) {
            try? fm.removeItem(at: directory.appendingPathComponent(name))
        }
        return dest
    }

    /// Expands an `Include` argument the way ssh does: `~` expansion, relative paths
    /// resolve against `~/.ssh`, and glob patterns.
    public static func resolveInclude(_ pattern: String, relativeTo base: URL = sshDirectory) -> [URL] {
        var path = (pattern as NSString).expandingTildeInPath
        if !path.hasPrefix("/") { path = base.appendingPathComponent(path).path }
        var g = glob_t()
        defer { globfree(&g) }
        guard glob(path, 0, nil, &g) == 0 else { return [] }
        var urls: [URL] = []
        for i in 0..<Int(g.gl_pathc) {
            if let p = g.gl_pathv[i] {
                let url = URL(fileURLWithPath: String(cString: p))
                var isDir: ObjCBool = false
                if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), !isDir.boolValue {
                    urls.append(url)
                }
            }
        }
        return urls
    }
}
