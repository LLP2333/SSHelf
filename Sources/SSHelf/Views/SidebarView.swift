import SwiftUI
import SSHConfigKit

struct SidebarView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        List(selection: $model.selection) {
            ForEach(model.files) { file in
                Section {
                    let preamble = file.document.preamble
                    if !preamble.directiveLines.isEmpty && matches(preamble) {
                        BlockRow(block: preamble)
                            .tag(BlockRef(fileID: file.id, blockID: preamble.id))
                    }
                    ForEach(file.document.sections.filter(matches)) { block in
                        BlockRow(block: block)
                            .tag(BlockRef(fileID: file.id, blockID: block.id))
                    }
                    .onMove(perform: model.searchText.isEmpty ? { model.move(in: file, from: $0, to: $1) } : nil)
                } header: {
                    FileHeader(file: file)
                }
            }
        }
        .searchable(text: $model.searchText, placement: .sidebar, prompt: "搜索主机、地址、用户")
        .contextMenu(forSelectionType: BlockRef.self) { refs in
            if refs.count == 1, let ref = refs.first, isSection(ref) {
                Button("复制主机") { model.duplicate(ref) }
            }
            let sections = refs.filter(isSection)
            if !sections.isEmpty {
                Divider()
                Button("删除", role: .destructive) { model.delete(sections) }
            }
        }
        .onDeleteCommand {
            if let ref = model.selection, isSection(ref) { model.delete([ref]) }
        }
    }

    private func isSection(_ ref: BlockRef) -> Bool {
        guard let file = model.file(ref.fileID), let block = file.document.block(id: ref.blockID) else { return false }
        return block.kind != .preamble
    }

    private func matches(_ block: ConfigBlock) -> Bool {
        let q = model.searchText.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return true }
        let haystack = [block.headerValue, block.note,
                        block.firstValue(for: "HostName") ?? "",
                        block.firstValue(for: "User") ?? ""]
        return haystack.contains { $0.lowercased().contains(q) }
    }
}

private struct FileHeader: View {
    let file: ConfigFile

    var body: some View {
        HStack(spacing: 4) {
            Text(file.displayName)
                .lineLimit(1)
                .truncationMode(.head)
            if file.isExternal {
                Image(systemName: "arrow.up.forward.square")
                    .help("这个文件在 ~/.ssh 之外，通常由其他应用生成，它们可能会覆盖你的修改。")
            }
            if file.isDirty {
                Circle().fill(.orange).frame(width: 6, height: 6)
                    .help("有未保存的修改")
            }
        }
        .help(file.url.path)
    }
}

struct BlockRow: View {
    let block: ConfigBlock

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).lineLimit(1)
                if let subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        } icon: {
            Image(systemName: icon)
        }
    }

    private var title: String {
        switch block.kind {
        case .preamble: "全局设置"
        case .host: block.headerValue.isEmpty ? "（未命名）" : block.headerValue
        case .match: "Match " + block.headerValue
        }
    }

    private var subtitle: String? {
        if block.kind == .preamble { return "所有主机之前的选项" }
        var s = block.firstValue(for: "HostName") ?? ""
        if let user = block.firstValue(for: "User") { s = s.isEmpty ? user : "\(user)@\(s)" }
        if let port = block.firstValue(for: "Port"), port != "22" { s += ":\(port)" }
        if s.isEmpty, let first = block.note.split(separator: "\n").first { return String(first) }
        return s.isEmpty ? nil : s
    }

    private var icon: String {
        switch block.kind {
        case .preamble: "globe"
        case .match: "line.3.horizontal.decrease.circle"
        case .host: block.isWildcard ? "asterisk.circle" : "server.rack"
        }
    }
}
