import SwiftUI
import SSHConfigKit

struct NewHostView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var alias = ""
    @State private var hostName = ""
    @State private var user = ""
    @State private var port = ""
    @State private var identityFile = ""
    @State private var note = ""
    @State private var targetFileID: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                IconTile(symbol: "plus", size: 48)
                VStack(alignment: .leading, spacing: 3) {
                    Text("新建主机").font(.title2.bold())
                    Text("填好后就能用 ssh \(patterns.first ?? "别名") 直接连接。")
                        .foregroundStyle(.secondary)
                }
            }

            Card("连接") {
                FieldRow("别名") {
                    TextField("", text: $alias, prompt: Text("例如 prod-web"))
                }
                if let dup = duplicate {
                    Warning("“\(dup)” 已经存在。")
                }
                FieldRow("HostName") {
                    TextField("", text: $hostName, prompt: Text("IP 或域名"))
                }
                FieldRow("User") {
                    TextField("", text: $user, prompt: Text("可选"))
                }
                FieldRow("Port") {
                    TextField("", text: $port, prompt: Text("22")).frame(width: 100)
                }
                FieldRow("IdentityFile") {
                    TextField("", text: $identityFile, prompt: Text("可选，例如 ~/.ssh/id_ed25519"))
                }
                FieldRow("备注") {
                    TextField("", text: $note, prompt: Text("可选"))
                }
            }

            if writableFiles.count > 1 {
                Card("位置") {
                    FieldRow("写入文件") {
                        Picker("", selection: $targetFileID) {
                            ForEach(writableFiles) { f in
                                Text(f.displayName).tag(Optional(f.id))
                            }
                        }
                        .labelsHidden()
                        .fixedSize()
                    }
                }
            }

            HStack {
                Label("会放在 Host * 之前，保存前可以再检查", systemImage: "info.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("创建", action: create)
                    .keyboardShortcut(.defaultAction)
                    .disabled(patterns.isEmpty)
            }
        }
        .textFieldStyle(.roundedBorder)
        .padding(24)
        .background(Color.page)
        .frame(width: 500)
        .onAppear { targetFileID = model.selectedFile?.id ?? model.mainFile?.id }
    }

    private var writableFiles: [ConfigFile] { model.files.filter { $0.isMain || !$0.isExternal } }

    private var patterns: [String] { SSHArguments.split(alias) }

    private var duplicate: String? {
        let existing = Set(model.allHostAliases)
        return patterns.first { existing.contains($0) }
    }

    private func create() {
        guard !patterns.isEmpty, let file = targetFileID.flatMap(model.file) ?? model.mainFile else { return }
        func clean(_ s: String) -> String { s.trimmingCharacters(in: .whitespaces) }
        model.addHost(
            to: file,
            patterns: patterns,
            options: [
                ("HostName", clean(hostName)),
                ("User", clean(user)),
                ("Port", clean(port)),
                ("IdentityFile", clean(identityFile)),
            ],
            note: clean(note)
        )
        dismiss()
    }
}
