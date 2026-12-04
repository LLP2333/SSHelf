import Foundation
import Testing
@testable import SSHConfigKit

let sample = """
# Global settings
Include ~/.orbstack/ssh/config

AddKeysToAgent yes

# Production web server
# managed by ops
Host prod-web web
    HostName 10.0.1.20
    User deploy
    Port=2222
    IdentityFile ~/.ssh/id_ed25519
    IdentityFile ~/.ssh/id_rsa

Host bastion
\tHostName bastion.example.com
\tUser   admin

Match host *.internal exec "test -f ~/.vpn"
  ProxyJump bastion

Host *
    ServerAliveInterval 60

"""

@Suite struct RoundTrip {
    @Test(arguments: [
        sample,
        "",
        "\n",
        "Host a",
        "Host a\n  HostName b",
        "Host a\r\n  HostName b\r\n",
        "Host a\r\n  HostName b\n",           // mixed endings
        "   \n\t\n# only comments\n",
        "Host \"my host\" other\n    User = root\n",
        "Host=a\nHostName=b\n",
        "Port\n",
    ])
    func parseRenderIsIdentity(_ text: String) {
        #expect(SSHConfigDocument(parsing: text).render() == text)
    }

    @Test func realUserConfigRoundTrips() throws {
        let url = ConfigFileIO.mainConfigURL
        guard let text = try ConfigFileIO.read(url).text else { return }
        #expect(SSHConfigDocument(parsing: text).render() == text)
    }
}

@Suite struct Structure {
    @Test func blocksAndLeadingComments() {
        let doc = SSHConfigDocument(parsing: sample)
        #expect(doc.sections.count == 4)
        let web = doc.sections[0]
        #expect(web.kind == .host)
        #expect(web.patterns == ["prod-web", "web"])
        #expect(web.note == "Production web server\nmanaged by ops")
        #expect(web.firstValue(for: "hostname") == "10.0.1.20")
        #expect(web.firstValue(for: "port") == "2222")
        #expect(web.values(for: "IdentityFile").count == 2)

        let bastion = doc.sections[1]
        #expect(bastion.firstValue(for: "HostName") == "bastion.example.com")
        #expect(bastion.firstValue(for: "User") == "admin")
        #expect(bastion.indentUnit == "\t")

        #expect(doc.sections[2].kind == .match)
        #expect(doc.sections[3].isWildcard)
        #expect(doc.preamble.leading.isEmpty)
        #expect(doc.includePatterns == ["~/.orbstack/ssh/config"])
    }

    @Test func directiveParsing() {
        let d = Directive.parse("  Port = 22  ")
        #expect(d.indent == "  ")
        #expect(d.key == "Port")
        #expect(d.separator == " = ")
        #expect(d.value == "22")
        #expect(d.trailing == "  ")
    }

    @Test func argumentSplitting() {
        #expect(SSHArguments.split("a  \"b c\" d") == ["a", "b c", "d"])
        #expect(SSHArguments.join(["a", "b c"]) == "a \"b c\"")
    }
}

@Suite struct Editing {
    @Test func editingOneValueOnlyChangesThatLine() {
        var doc = SSHConfigDocument(parsing: sample)
        let id = doc.sections[0].id
        doc.update(id) { $0.setFirstValue("2200", for: "Port") }
        let expected = sample.replacingOccurrences(of: "Port=2222", with: "Port=2200")
        #expect(doc.render() == expected)
    }

    @Test func addingValueUsesBlockIndent() {
        var doc = SSHConfigDocument(parsing: sample)
        let id = doc.sections[1].id
        doc.update(id) { $0.setFirstValue("22", for: "Port") }
        #expect(doc.render().contains("\tUser   admin\n\tPort 22\n\nMatch"))
    }

    @Test func removingValue() {
        var doc = SSHConfigDocument(parsing: sample)
        let id = doc.sections[0].id
        doc.update(id) { $0.setFirstValue(nil, for: "User") }
        #expect(!doc.render().contains("User deploy"))
    }

    @Test func renameHeaderKeepsRest() {
        var doc = SSHConfigDocument(parsing: sample)
        doc.update(doc.sections[1].id) { $0.headerValue = "jump" }
        #expect(doc.render() == sample.replacingOccurrences(of: "Host bastion\n", with: "Host jump\n"))
    }

    @Test func noteEditing() {
        var doc = SSHConfigDocument(parsing: sample)
        doc.update(doc.sections[1].id) { $0.note = "Jump box" }
        #expect(doc.render().contains("\n# Jump box\nHost bastion\n"))
        doc.update(doc.sections[1].id) { $0.note = "" }
        #expect(doc.render() == sample)
    }

    @Test func addHostGoesBeforeCatchAll() {
        var doc = SSHConfigDocument(parsing: sample)
        doc.addHost(patterns: ["new"], options: [("HostName", "1.2.3.4"), ("User", "")])
        let titles = doc.sections.map(\.headerValue)
        #expect(titles == ["prod-web web", "bastion", "host *.internal exec \"test -f ~/.vpn\"", "new", "*"])
        #expect(doc.render().contains("  ProxyJump bastion\n\nHost new\n    HostName 1.2.3.4\n\nHost *\n"))
    }

    @Test func addHostToEmptyFile() {
        var doc = SSHConfigDocument(parsing: "")
        doc.addHost(patterns: ["a"], options: [("HostName", "b")])
        doc.addHost(patterns: ["c"], options: [("HostName", "d")])
        #expect(doc.render() == "Host a\n    HostName b\n\nHost c\n    HostName d\n")
    }

    @Test func compactFilesStayCompact() {
        var doc = SSHConfigDocument(parsing: "Host a\n  User x\nHost b\n  User y\n")
        doc.addHost(patterns: ["c"])
        #expect(doc.render() == "Host a\n  User x\nHost b\n  User y\nHost c\n")
    }

    @Test func moveAndDelete() {
        var doc = SSHConfigDocument(parsing: sample)
        doc.moveSections(fromOffsets: [3], toOffset: 0)   // Host * to top
        #expect(doc.sections.map(\.headerValue).first == "*")
        let text = doc.render()
        #expect(text.hasPrefix("# Global settings\nInclude ~/.orbstack/ssh/config\n\nAddKeysToAgent yes\n\nHost *\n    ServerAliveInterval 60\n\n# Production web server"))

        doc.remove(doc.sections[0].id)
        #expect(doc.sections.count == 3)
        #expect(!doc.render().contains("ServerAliveInterval"))
    }

    @Test func movingLastBlockAddsSeparator() {
        var doc = SSHConfigDocument(parsing: "Host a\n  User x\n\nHost b\n  User y")
        doc.moveSections(fromOffsets: [1], toOffset: 0)
        #expect(doc.render() == "Host b\n  User y\n\nHost a\n  User x\n")
    }

    @Test func duplicate() {
        var doc = SSHConfigDocument(parsing: sample)
        let copy = doc.duplicate(doc.sections[1].id)
        #expect(doc.sections[2].id == copy)
        #expect(doc.sections[2].headerValue == "bastion-copy")
        #expect(doc.sections[2].firstValue(for: "HostName") == "bastion.example.com")
    }
}

@Suite struct Diff {
    @Test func simpleDiff() {
        let d = LineDiff.diff(old: "a\nb\nc\n", new: "a\nB\nc\nd\n")
        #expect(d.map(\.kind) == [.same, .removed, .added, .same, .added])
    }
}

@Suite struct FileIO {
    @Test func atomicWriteKeepsPermissionsAndBacksUp() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("sshelf-test-\(UUID())")
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("config")
        let backups = dir.appendingPathComponent("backups")

        #expect(try ConfigFileIO.write("Host a\n", to: file, backupDirectory: backups) == nil)
        var perms = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int
        #expect(perms == 0o600)

        chmod(file.path, 0o644)
        let backup = try ConfigFileIO.write("Host b\n", to: file, backupDirectory: backups)
        perms = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int
        #expect(perms == 0o644)
        #expect(try String(contentsOf: file, encoding: .utf8) == "Host b\n")
        #expect(try String(contentsOf: #require(backup), encoding: .utf8) == "Host a\n")
    }

    @Test func writesThroughSymlink() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("sshelf-test-\(UUID())")
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let real = dir.appendingPathComponent("real")
        let link = dir.appendingPathComponent("link")
        try "x\n".write(to: real, atomically: true, encoding: .utf8)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)
        try ConfigFileIO.write("y\n", to: link, backupDirectory: dir.appendingPathComponent("b"))
        #expect(try String(contentsOf: real, encoding: .utf8) == "y\n")
        let type = try FileManager.default.attributesOfItem(atPath: link.path)[.type] as? FileAttributeType
        #expect(type == .typeSymbolicLink)
    }
}
