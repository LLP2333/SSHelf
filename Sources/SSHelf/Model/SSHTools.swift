import AppKit
import Foundation

struct ToolResult: Sendable {
    let title: String
    let command: String
    let exitCode: Int32
    let output: String
    var succeeded: Bool { exitCode == 0 }
}

enum SSHTools {
    static let sshPath = "/usr/bin/ssh"

    /// Runs a command off the main thread, capturing stdout and stderr together.
    static func run(_ executable: String, _ args: [String], timeout: TimeInterval = 20) async -> (Int32, String) {
        await Task.detached {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: executable)
            process.arguments = args
            process.standardInput = FileHandle.nullDevice
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = pipe
            do {
                try process.run()
            } catch {
                return (-1, error.localizedDescription)
            }
            let timer = DispatchWorkItem { if process.isRunning { process.terminate() } }
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: timer)
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            timer.cancel()
            return (process.terminationStatus, String(decoding: data, as: UTF8.self))
        }.value
    }

    /// Path to give `ssh -F`. When the main config has unsaved edits, they are written
    /// to a private temp file so the result reflects what you see in the editor.
    @MainActor
    static func configPathForTools(_ model: AppModel) -> String {
        guard let main = model.mainFile else { return "/dev/null" }
        guard main.isDirty else { return main.url.path }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("SSHelf", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let url = dir.appendingPathComponent("config-preview")
        FileManager.default.createFile(atPath: url.path, contents: Data(main.text.utf8), attributes: [.posixPermissions: 0o600])
        return url.path
    }

    @MainActor
    static func effectiveConfig(host: String, model: AppModel) async -> ToolResult {
        let args = ["-G", "-F", configPathForTools(model), host]
        let (code, out) = await run(sshPath, args)
        return ToolResult(title: "\(host) 的最终生效配置", command: "ssh " + args.joined(separator: " "), exitCode: code, output: out)
    }

    @MainActor
    static func testConnection(host: String, model: AppModel) async -> ToolResult {
        let args = ["-F", configPathForTools(model), "-o", "BatchMode=yes", "-o", "ConnectTimeout=8", host, "exit 0"]
        let (code, out) = await run(sshPath, args, timeout: 25)
        let summary = code == 0 ? "连接成功 ✓" : "连接失败（退出码 \(code)）"
        let detail = out.isEmpty ? "" : "\n\n" + out
        let note = code != 0 && out.contains("Permission denied")
            ? "\n\n提示：测试使用 BatchMode，不会询问密码或口令。如果这台主机需要输入密码，测试失败是正常的。"
            : ""
        let pqNote = out.contains("post-quantum")
            ? "\n\n说明：“post-quantum key exchange” 只是警告，不是错误。它表示服务器的 OpenSSH 版本较旧，不支持抗量子密钥交换，不影响连接；升级服务器端 OpenSSH 后会消失。"
            : ""
        return ToolResult(title: "测试连接 \(host)", command: "ssh " + args.joined(separator: " "), exitCode: code, output: summary + detail + note + pqNote)
    }

    /// Opens Terminal.app running `ssh host` via a temporary .command file
    /// (no Automation permission needed). Uses the saved config on disk.
    static func openInTerminal(host: String) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("SSHelf", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("ssh-\(UUID().uuidString.prefix(8)).command")
        let quoted = "'" + host.replacingOccurrences(of: "'", with: "'\\''") + "'"
        let script = "#!/bin/zsh\nrm -f \"$0\"\nexec ssh \(quoted)\n"
        FileManager.default.createFile(atPath: url.path, contents: Data(script.utf8), attributes: [.posixPermissions: 0o700])
        NSWorkspace.shared.open(url)
    }
}
