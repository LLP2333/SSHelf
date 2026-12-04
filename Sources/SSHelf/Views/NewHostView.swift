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
        VStack(spacing: 0) {
            Form {
                Section {
                    TextField("别名 (Host)", text: $alias, prompt: Text("例如 prod-web，连接时用 ssh prod-web"))
                    if let dup = duplicate {
                        Warning("“\(dup)” 已经存在。")
                    }
                    TextField("HostName", text: $hostName, prompt: Text("IP 或域名"))
                    TextField("User", text: $user, prompt: Text("可选"))
                    TextField("Port", text: $port, prompt: Text("22"))
                    TextField("IdentityFile", text: $identityFile, prompt: Text("可选，例如 ~/.ssh/id_ed25519"))
                    TextField("备注", text: $note, prompt: Text("可选"))
                }
                if writableFiles.count > 1 {
                    Section {
                        Picker("写入文件", selection: $targetFileID) {
                            ForEach(writableFiles) { f in
                                Text(f.displayName).tag(Optional(f.id))
                            }
                        }
                    }
                }
            }
            .formStyle(.grouped)

            HStack {
                Text("新主机会放在 Host * 之前。")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("创建", action: create)
                    .keyboardShortcut(.defaultAction)
                    .disabled(patterns.isEmpty)
            }
            .padding()
        }
        .frame(width: 460)
        .onAppear { targetFileID = model.selectedFile?.id ?? model.mainFile?.id }
    }

    private var writableFiles: [ConfigFile] { model.files.filter { $0.isMain || !$0.isExternal } }

    private var patterns: [String] { SSHArguments.split(alias) }

    private var duplicate: String? {
        let existing = Set(model.allHostAliases)
        return patterns.first { existing.contains($0) }
    }

    private func create() {
        guard !patterns.isEmpty, let file = model.file(targetFileID ?? UUID()) ?? model.mainFile else { return }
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
