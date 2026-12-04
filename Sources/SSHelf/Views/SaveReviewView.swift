import SwiftUI
import SSHConfigKit

/// Shows a diff of every modified file before writing anything.
struct SaveReviewView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("确认保存").font(.title2.bold())
            Text("将写入以下文件。原文件会先备份到 ~/Library/Application Support/SSHelf/Backups。")
                .font(.callout).foregroundStyle(.secondary)

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(model.dirtyFiles) { file in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Image(systemName: "doc.text")
                                Text(file.url.path).font(.headline)
                                if !file.existsOnDisk { Text("新文件").font(.caption).foregroundStyle(.green) }
                            }
                            if file.isExternal {
                                Warning("这个文件可能由其他应用管理，它们之后可能会覆盖你的修改。")
                            }
                            if file.hasExternalChange {
                                Warning("这个文件在磁盘上已被其他程序修改，保存会覆盖那些修改（已有备份）。")
                            }
                            DiffView(lines: LineDiff.diff(old: file.diskText, new: file.text))
                        }
                    }
                }
                .padding(.vertical, 4)
            }

            HStack {
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("保存") {
                    model.save()
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(model.dirtyFiles.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 720, height: 560)
    }
}

/// Unified diff with unchanged runs collapsed to 3 lines of context.
struct DiffView: View {
    let lines: [DiffLine]
    private let context = 3

    private enum Item: Identifiable {
        case line(DiffLine)
        case gap(Int, count: Int)
        var id: String {
            switch self {
            case .line(let l): "l\(l.id)"
            case .gap(let at, _): "g\(at)"
            }
        }
    }

    private var items: [Item] {
        let changed = lines.indices.filter { lines[$0].kind != .same }
        var keep = Set<Int>()
        for i in changed {
            for j in max(0, i - context)...min(lines.count - 1, i + context) { keep.insert(j) }
        }
        var result: [Item] = []
        var skipped = 0
        for i in lines.indices {
            if keep.contains(i) {
                if skipped > 0 { result.append(.gap(i, count: skipped)); skipped = 0 }
                result.append(.line(lines[i]))
            } else {
                skipped += 1
            }
        }
        if skipped > 0 { result.append(.gap(lines.count, count: skipped)) }
        return result
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(items) { item in
                switch item {
                case .line(let l):
                    HStack(spacing: 0) {
                        Text(l.oldNumber.map(String.init) ?? "").frame(width: 34, alignment: .trailing)
                        Text(l.newNumber.map(String.init) ?? "").frame(width: 34, alignment: .trailing)
                        Text(symbol(l.kind)).frame(width: 18)
                        Text(l.text.isEmpty ? " " : l.text)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .foregroundStyle(l.kind == .same ? .secondary : .primary)
                    .background(background(l.kind))
                case .gap(_, let count):
                    Text("⋯ \(count) 行未改动")
                        .foregroundStyle(.tertiary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 2)
                }
            }
        }
        .font(.system(.callout, design: .monospaced))
        .textSelection(.enabled)
        .padding(.vertical, 4)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 6))
    }

    private func symbol(_ k: DiffLine.Kind) -> String {
        switch k { case .same: " "; case .added: "+"; case .removed: "−" }
    }

    private func background(_ k: DiffLine.Kind) -> Color {
        switch k { case .same: .clear; case .added: .green.opacity(0.18); case .removed: .red.opacity(0.18) }
    }
}
