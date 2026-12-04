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
        .safeAreaInset(edge: .bottom, spacing: 0) { summary }
        .onDeleteCommand {
            if let ref = model.selection, isSection(ref) { model.delete([ref]) }
        }
    }

    private var summary: some View {
        let hosts = model.files.flatMap { $0.document.sections }.filter { $0.kind == .host && !$0.isWildcard }.count
        return HStack(spacing: 6) {
            Text("\(hosts) 个主机 · \(model.files.count) 个文件")
            Spacer()
            if model.hasUnsavedChanges {
                Circle().fill(.orange).frame(width: 6, height: 6)
                Text("有未保存的修改")
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .overlay(alignment: .top) { Divider() }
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
        HStack(spacing: 5) {
            Image(systemName: file.isExternal ? "arrow.up.forward.square" : "doc.text")
                .foregroundStyle(.tertiary)
            Text(file.displayName)
                .lineLimit(1)
                .truncationMode(.head)
            Spacer(minLength: 4)
            if file.isDirty {
                Text("未保存")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.orange)
            }
        }
        .help(file.isExternal
              ? "\(file.url.path)\n这个文件在 ~/.ssh 之外，通常由其他应用生成，它们可能会覆盖你的修改。"
              : file.url.path)
    }
}

struct BlockRow: View {
    let block: ConfigBlock

    var body: some View {
        HStack(spacing: 10) {
            BlockIcon(block: block, size: 26)
            VStack(alignment: .leading, spacing: 1) {
                Text(block.displayTitle)
                    .fontWeight(.medium)
                    .lineLimit(1)
                if let subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .padding(.vertical, 3)
    }

    private var subtitle: String? {
        if block.kind == .preamble { return "对所有主机生效" }
        if let s = block.connectionSummary { return s }
        if let first = block.note.split(separator: "\n").first { return String(first) }
        return nil
    }
}
