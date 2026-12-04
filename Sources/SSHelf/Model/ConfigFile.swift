import Foundation
import Observation
import SSHConfigKit

/// One config file on disk (the main `~/.ssh/config` or a file it includes).
@MainActor @Observable
final class ConfigFile: Identifiable {
    let id = UUID()
    let url: URL
    let isMain: Bool
    var document: SSHConfigDocument
    private(set) var diskText: String
    private(set) var diskModified: Date?
    private(set) var existsOnDisk: Bool
    /// Set when the file changed on disk while we had unsaved edits.
    var hasExternalChange = false

    init(url: URL, isMain: Bool, text: String?, modified: Date?) {
        self.url = url
        self.isMain = isMain
        self.diskText = text ?? ""
        self.diskModified = modified
        self.existsOnDisk = text != nil
        self.document = SSHConfigDocument(parsing: text ?? "")
    }

    var text: String { document.render() }
    var isDirty: Bool { text != diskText }

    var displayName: String {
        let ssh = ConfigFileIO.sshDirectory.path + "/"
        if url.path.hasPrefix(ssh) { return String(url.path.dropFirst(ssh.count)) }
        return (url.path as NSString).abbreviatingWithTildeInPath
    }

    /// Lives outside ~/.ssh — usually written by another app (OrbStack, Colima, …).
    var isExternal: Bool { !url.path.hasPrefix(ConfigFileIO.sshDirectory.path + "/") }

    func save() throws -> URL? {
        let text = self.text
        let backup = try ConfigFileIO.write(text, to: url)
        diskText = text
        diskModified = ConfigFileIO.modificationDate(url)
        existsOnDisk = true
        hasExternalChange = false
        return backup
    }

    func revertToDisk() throws {
        let (text, modified) = try ConfigFileIO.read(url)
        diskText = text ?? ""
        diskModified = modified
        existsOnDisk = text != nil
        document = SSHConfigDocument(parsing: diskText)
        hasExternalChange = false
    }

    /// Returns true if the document was reloaded because of an outside change.
    func checkDisk() -> Bool {
        let modified = ConfigFileIO.modificationDate(url)
        guard modified != diskModified else { return false }
        guard let (text, _) = try? ConfigFileIO.read(url) else { return false }
        diskModified = modified
        if (text ?? "") == diskText { return false }
        if isDirty {
            hasExternalChange = true
            return false
        }
        diskText = text ?? ""
        existsOnDisk = text != nil
        document = SSHConfigDocument(parsing: diskText)
        return true
    }

    /// Keep our edits but treat the current disk content as the new baseline.
    func acceptExternalChangeKeepingEdits() {
        if let (text, modified) = try? ConfigFileIO.read(url) {
            diskText = text ?? ""
            diskModified = modified
        }
        hasExternalChange = false
    }
}
