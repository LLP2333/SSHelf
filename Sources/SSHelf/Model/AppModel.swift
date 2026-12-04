import AppKit
import Foundation
import Observation
import SSHConfigKit

struct BlockRef: Hashable {
    let fileID: UUID
    let blockID: UUID
}

@MainActor @Observable
final class AppModel {
    static let shared = AppModel()

    var files: [ConfigFile] = []
    var selection: BlockRef?
    var searchText = ""
    var showRawEditor = false
    var isReviewingSave = false
    var isAddingHost = false
    var isConfirmingRevert = false
    var errorMessage: String?
    var statusMessage: String?

    private var pollTimer: Timer?

    init() {
        load()
        applyDebugArguments()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in
            Task { @MainActor in AppModel.shared.checkExternalChanges() }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in AppModel.shared.checkExternalChanges() }
        }
    }

    /// Launch flags for screenshots and debugging. Nothing here writes to disk.
    /// `--select <host>` preselects a section; `--show newhost|toast|dirty` opens the
    /// new-host sheet, shows a status toast, or makes an unsaved in-memory edit.
    private func applyDebugArguments() {
        let args = ProcessInfo.processInfo.arguments
        func value(_ flag: String) -> String? {
            guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
            return args[i + 1]
        }
        if let host = value("--select") {
            for file in files {
                if let b = file.document.sections.first(where: { $0.patterns.contains(host) }) {
                    selection = BlockRef(fileID: file.id, blockID: b.id)
                    break
                }
            }
        }
        switch value("--show") {
        case "newhost": isAddingHost = true
        case "toast": statusMessage = "已保存，原文件已备份"
        case "dirty":
            if let ref = selection { file(ref.fileID)?.document.update(ref.blockID) { $0.note = "示例备注" } }
        default: break
        }
    }

    // MARK: Loading

    /// Loads ~/.ssh/config and every file it includes (recursively, each file once).
    func load() {
        let remembered = rememberSelection()
        var result: [ConfigFile] = []
        var seen = Set<String>()

        func visit(_ url: URL, isMain: Bool) {
            let key = url.resolvingSymlinksInPath().path
            guard seen.insert(key).inserted else { return }
            do {
                let (text, modified) = try ConfigFileIO.read(url)
                let file = ConfigFile(url: url, isMain: isMain, text: text, modified: modified)
                result.append(file)
                for pattern in file.document.includePatterns {
                    for included in ConfigFileIO.resolveInclude(pattern) {
                        visit(included, isMain: false)
                    }
                }
            } catch {
                errorMessage = error.localizedDescription
            }
        }

        visit(ConfigFileIO.mainConfigURL, isMain: true)
        files = result
        restoreSelection(remembered)
    }

    var hasUnsavedChanges: Bool { files.contains { $0.isDirty } }
    var dirtyFiles: [ConfigFile] { files.filter(\.isDirty) }
    var mainFile: ConfigFile? { files.first { $0.isMain } }

    func save() {
        var backups: [URL] = []
        for file in dirtyFiles {
            do {
                if let backup = try file.save() { backups.append(backup) }
            } catch {
                errorMessage = "保存 \(file.displayName) 失败：\(error.localizedDescription)"
                return
            }
        }
        // Include lines may have changed, so rebuild the file list.
        load()
        statusMessage = backups.isEmpty ? "已保存" : "已保存，原文件已备份"
    }

    /// Reload from disk; asks first if that would throw away edits.
    func requestRevert() {
        if hasUnsavedChanges { isConfirmingRevert = true } else { revertAll() }
    }

    func revertAll() {
        let discarded = hasUnsavedChanges
        load()
        statusMessage = discarded ? "已放弃未保存的修改" : "已重新读取配置文件"
    }

    func checkExternalChanges() {
        let remembered = rememberSelection()
        var reloaded = false
        for file in files where file.checkDisk() { reloaded = true }
        if reloaded {
            // Block IDs change on reparse; keep the selection by position.
            restoreSelection(remembered)
            statusMessage = "检测到文件被外部修改，已自动重新载入"
        }
    }

    // MARK: Selection

    private struct RememberedSelection { let path: String; let index: Int }

    private func rememberSelection() -> RememberedSelection? {
        guard let ref = selection, let file = file(ref.fileID), let i = file.document.index(of: ref.blockID) else { return nil }
        return RememberedSelection(path: file.url.path, index: i)
    }

    private func restoreSelection(_ r: RememberedSelection?) {
        guard let r, let file = files.first(where: { $0.url.path == r.path }) else {
            selection = nil
            return
        }
        let blocks = file.document.blocks
        guard !blocks.isEmpty else { selection = nil; return }
        selection = BlockRef(fileID: file.id, blockID: blocks[min(r.index, blocks.count - 1)].id)
    }

    func file(_ id: UUID) -> ConfigFile? { files.first { $0.id == id } }

    var selectedFile: ConfigFile? { selection.flatMap { file($0.fileID) } }

    // MARK: Raw editing

    /// Replaces a file's whole text (from the raw editor), keeping the selected position.
    func setRawText(_ text: String, for file: ConfigFile) {
        guard text != file.text else { return }
        var index: Int?
        if let ref = selection, ref.fileID == file.id { index = file.document.index(of: ref.blockID) }
        file.document = SSHConfigDocument(parsing: text)
        if let index {
            let blocks = file.document.blocks
            selection = BlockRef(fileID: file.id, blockID: blocks[min(index, blocks.count - 1)].id)
        }
    }

    // MARK: Structural edits

    func addHost(to file: ConfigFile, patterns: [String], options: [(key: String, value: String)], note: String) {
        let id = file.document.addHost(patterns: patterns, options: options, note: note)
        showRawEditor = false
        selection = BlockRef(fileID: file.id, blockID: id)
    }

    func duplicate(_ ref: BlockRef) {
        guard let file = file(ref.fileID), let id = file.document.duplicate(ref.blockID) else { return }
        selection = BlockRef(fileID: file.id, blockID: id)
    }

    func delete(_ refs: Set<BlockRef>) {
        for ref in refs {
            file(ref.fileID)?.document.remove(ref.blockID)
        }
        if let s = selection, refs.contains(s) { selection = nil }
    }

    func move(in file: ConfigFile, from source: IndexSet, to destination: Int) {
        file.document.moveSections(fromOffsets: source, toOffset: destination)
    }

    /// Concrete host aliases across all files (for ProxyJump suggestions etc.).
    var allHostAliases: [String] {
        files.flatMap { $0.document.sections }
            .filter { $0.kind == .host }
            .flatMap(\.patterns)
            .filter { !$0.contains("*") && !$0.contains("?") && !$0.hasPrefix("!") }
    }
}
