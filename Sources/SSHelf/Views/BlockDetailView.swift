import AppKit
import SwiftUI
import SSHConfigKit

/// Edits one `Host` / `Match` section (or the preamble) of a file.
struct BlockDetailView: View {
    @Environment(AppModel.self) private var model
    let file: ConfigFile
    let blockID: UUID

    @State private var showingAddOption = false
    @State private var toolResult: ToolResult?
    @State private var runningTool = false
    @State private var testHost = ""

    /// Fields that get their own form row; only their first occurrence is shown there.
    private static let formKeys = ["HostName", "User", "Port", "IdentityFile", "ProxyJump", "ForwardAgent"]

    private var block: ConfigBlock { file.document.block(id: blockID) ?? ConfigBlock(kind: .preamble, header: nil) }

    var body: some View {
        Form {
            if block.kind != .preamble {
                headerSection
                connectionSection
            }
            optionsSection
            if block.kind != .preamble { toolsSection }
            rawSection
        }
        .formStyle(.grouped)
        .navigationTitle(navigationTitle)
        .navigationSubtitle(file.displayName)
        .sheet(item: $toolResult) { ToolResultView(result: $0) }
        .onAppear { testHost = defaultTestHost }
    }

    private var navigationTitle: String {
        switch block.kind {
        case .preamble: "全局设置"
        case .host: block.headerValue.isEmpty ? "（未命名）" : block.headerValue
        case .match: "Match"
        }
    }

    // MARK: Sections

    private var headerSection: some View {
        Section {
            if block.kind == .host {
                TextField("Host", text: headerBinding, prompt: Text("别名，可写多个，用空格分隔"))
                if block.patterns.isEmpty {
                    Warning("Host 不能为空。")
                } else if let dup = duplicateAlias {
                    Warning("别名 “\(dup)” 在前面已经出现过，ssh 只会使用最先匹配到的那一段。")
                }
            } else {
                TextField("Match", text: headerBinding, prompt: Text("条件，例如 host *.corp exec \"…\""))
            }
            TextField("备注", text: noteBinding, prompt: Text("写在 Host 上方的注释"), axis: .vertical)
                .lineLimit(1...4)
        }
    }

    private var connectionSection: some View {
        Section("连接") {
            TextField("HostName", text: binding("HostName"), prompt: Text("IP 或域名，如 10.0.0.1"))
            TextField("User", text: binding("User"), prompt: Text("登录用户名"))
            TextField("Port", text: binding("Port"), prompt: Text("22"))
            if let port = block.firstValue(for: "Port"), Int(port).map({ !(1...65535).contains($0) }) ?? !port.contains("%") {
                Warning("端口应该是 1–65535 之间的数字。")
            }
            LabeledContent("IdentityFile") {
                HStack {
                    TextField("IdentityFile", text: binding("IdentityFile"), prompt: Text("~/.ssh/id_ed25519"))
                        .labelsHidden()
                    Button("选择…", action: chooseIdentityFile)
                }
            }
            if let path = block.firstValue(for: "IdentityFile"), !identityFileExists(path) {
                Warning("找不到这个文件。")
            }
            LabeledContent("ProxyJump") {
                HStack {
                    TextField("ProxyJump", text: binding("ProxyJump"), prompt: Text("跳板机，如 bastion"))
                        .labelsHidden()
                    Menu {
                        ForEach(model.allHostAliases.filter { !block.patterns.contains($0) }, id: \.self) { alias in
                            Button(alias) { set("ProxyJump", alias) }
                        }
                    } label: {
                        Image(systemName: "list.bullet")
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .help("从已有主机中选择")
                }
            }
            Picker("ForwardAgent", selection: binding("ForwardAgent")) {
                Text("默认").tag("")
                Text("yes").tag("yes")
                Text("no").tag("no")
                let current = block.firstValue(for: "ForwardAgent") ?? ""
                if !["", "yes", "no"].contains(current) { Text(current).tag(current) }
            }
        }
    }

    private var optionsSection: some View {
        Section {
            let lines = otherOptionLines
            if lines.isEmpty {
                Text("没有其他选项").foregroundStyle(.secondary)
            }
            ForEach(lines) { line in
                OptionRow(file: file, blockID: blockID, line: line)
            }
        } header: {
            HStack {
                Text(block.kind == .preamble ? "全局选项" : "其他选项")
                Spacer()
                Button {
                    showingAddOption = true
                } label: {
                    Label("添加选项", systemImage: "plus")
                }
                .buttonStyle(.borderless)
                .popover(isPresented: $showingAddOption, arrowEdge: .trailing) {
                    AddOptionView { key, value in
                        file.document.update(blockID) { $0.appendDirective(key: key, value: value) }
                    }
                }
            }
        } footer: {
            if block.kind == .preamble {
                Text("这里的选项写在所有 Host 之前，对每个连接都生效（除非已被先前的值覆盖）。")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var toolsSection: some View {
        Section {
            if block.isWildcard {
                TextField("测试用主机名", text: $testHost, prompt: Text("输入一个会匹配这一段的主机名"))
            }
            HStack {
                Button("查看最终生效配置") { runTool { await SSHTools.effectiveConfig(host: targetHost, model: model) } }
                    .help("运行 ssh -G，显示合并所有规则之后实际使用的配置")
                if block.kind == .host && !block.isWildcard {
                    Button("测试连接") { runTool { await SSHTools.testConnection(host: targetHost, model: model) } }
                        .help("用 BatchMode 尝试登录并立刻退出")
                    Button("在终端中打开") { SSHTools.openInTerminal(host: targetHost) }
                        .help("在“终端”里运行 ssh \(targetHost)（使用已保存的配置）")
                }
                if runningTool { ProgressView().controlSize(.small) }
            }
            .disabled(targetHost.isEmpty || runningTool)
        } header: {
            Text("工具")
        } footer: {
            if file.isDirty && !file.isMain {
                Text("提示：这个文件的未保存修改不会反映在工具结果中，请先保存。")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var rawSection: some View {
        Section("原文") {
            Text(block.allLines.map(\.raw).joined(separator: "\n"))
                .font(.system(.callout, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: Helpers

    private var otherOptionLines: [ConfigLine] {
        if block.kind == .preamble { return block.directiveLines }
        let shownInForm = Set(Self.formKeys.compactMap { block.firstLineID(for: $0) })
        return block.directiveLines.filter { !shownInForm.contains($0.id) }
    }

    private var defaultTestHost: String { block.isWildcard ? "" : (block.patterns.first ?? "") }

    private var targetHost: String {
        block.isWildcard ? testHost.trimmingCharacters(in: .whitespaces) : (block.patterns.first ?? "")
    }

    private var duplicateAlias: String? {
        var earlier = Set<String>()
        for f in model.files {
            for b in f.document.sections where b.kind == .host {
                if b.id == blockID {
                    return block.patterns.first { earlier.contains($0) && !$0.contains("*") }
                }
                earlier.formUnion(b.patterns)
            }
        }
        return nil
    }

    private func runTool(_ work: @escaping @MainActor () async -> ToolResult) {
        runningTool = true
        Task {
            toolResult = await work()
            runningTool = false
        }
    }

    private var headerBinding: Binding<String> {
        Binding(
            get: { block.headerValue },
            set: { v in file.document.update(blockID) { $0.headerValue = v } }
        )
    }

    private var noteBinding: Binding<String> {
        Binding(
            get: { block.note },
            set: { v in file.document.update(blockID) { $0.note = v } }
        )
    }

    private func binding(_ key: String) -> Binding<String> {
        Binding(
            get: { block.firstValue(for: key) ?? "" },
            set: { set(key, $0) }
        )
    }

    private func set(_ key: String, _ value: String) {
        file.document.update(blockID) { $0.setFirstValue(value.isEmpty ? nil : value, for: key) }
    }

    private func identityFileExists(_ path: String) -> Bool {
        if path.contains("%") || path.lowercased() == "none" { return true }
        let expanded = (SSHArguments.split(path).first.map { $0 as NSString })?.expandingTildeInPath ?? path
        let full = expanded.hasPrefix("/") ? expanded : ConfigFileIO.sshDirectory.appendingPathComponent(expanded).path
        return FileManager.default.fileExists(atPath: full)
    }

    private func chooseIdentityFile() {
        let panel = NSOpenPanel()
        panel.directoryURL = ConfigFileIO.sshDirectory
        panel.showsHiddenFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.message = "选择私钥文件（不是 .pub 公钥）"
        guard panel.runModal() == .OK, var path = panel.url?.path else { return }
        if path.hasSuffix(".pub") { path.removeLast(4) }
        set("IdentityFile", SSHArguments.join([(path as NSString).abbreviatingWithTildeInPath]))
    }
}

// MARK: - Option row

private struct OptionRow: View {
    let file: ConfigFile
    let blockID: UUID
    let line: ConfigLine

    private var directive: Directive { line.directive ?? Directive(key: "", value: "") }

    var body: some View {
        HStack(spacing: 8) {
            KeywordField(text: Binding(
                get: { directive.key },
                set: { v in file.document.update(blockID) { $0.updateLine(id: line.id, key: v) } }
            ))
            .frame(width: 190)

            TextField("值", text: Binding(
                get: { directive.value },
                set: { v in file.document.update(blockID) { $0.updateLine(id: line.id, value: v) } }
            ))
            .labelsHidden()

            if let choices = SSHKeywords.lookup(directive.key)?.choices, !choices.isEmpty {
                Menu {
                    ForEach(choices, id: \.self) { c in
                        Button(c) { file.document.update(blockID) { $0.updateLine(id: line.id, value: c) } }
                    }
                } label: { Image(systemName: "chevron.up.chevron.down") }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
            }

            Button {
                file.document.update(blockID) { $0.removeLine(id: line.id) }
            } label: {
                Image(systemName: "minus.circle.fill").foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
            .help("删除这一行")
        }
        .help(SSHKeywords.lookup(directive.key)?.summary ?? "")
    }
}

/// Text field for an option name, with completion from the known keyword list.
struct KeywordField: View {
    @Binding var text: String

    var body: some View {
        TextField("选项", text: $text, prompt: Text("选项名"))
            .labelsHidden()
            .font(.system(.body, design: .monospaced))
            .textInputSuggestions {
                ForEach(SSHKeywords.suggestions(for: text).prefix(12)) { k in
                    Text(k.name).textInputCompletion(k.name)
                }
            }
    }
}

private struct AddOptionView: View {
    var onAdd: (String, String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var key = ""
    @State private var value = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("添加选项").font(.headline)
            KeywordField(text: $key)
            if let k = SSHKeywords.lookup(key) {
                Text(k.summary).font(.caption).foregroundStyle(.secondary)
            }
            TextField("值", text: $value, prompt: Text("值"))
                .onSubmit(add)
            if let choices = SSHKeywords.lookup(key)?.choices, !choices.isEmpty {
                HStack {
                    ForEach(choices.prefix(5), id: \.self) { c in
                        Button(c) { value = c }.controlSize(.small)
                    }
                }
            }
            HStack {
                Spacer()
                Button("取消") { dismiss() }
                Button("添加", action: add)
                    .keyboardShortcut(.defaultAction)
                    .disabled(key.trimmingCharacters(in: .whitespaces).isEmpty || key.contains(" "))
            }
        }
        .padding()
        .frame(width: 320)
    }

    private func add() {
        let k = key.trimmingCharacters(in: .whitespaces)
        guard !k.isEmpty, !k.contains(" ") else { return }
        onAdd(SSHKeywords.canonical(k), value.trimmingCharacters(in: .whitespaces))
        dismiss()
    }
}

struct Warning: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Label(text, systemImage: "exclamationmark.triangle.fill")
            .font(.caption)
            .foregroundStyle(.orange)
    }
}

extension ToolResult: Identifiable {
    var id: String { command + output }
}

struct ToolResultView: View {
    let result: ToolResult
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: result.succeeded ? "checkmark.circle.fill" : "xmark.octagon.fill")
                    .foregroundStyle(result.succeeded ? .green : .red)
                Text(result.title).font(.headline)
            }
            Text(result.command)
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
            ScrollView {
                Text(result.output.isEmpty ? "（无输出）" : result.output)
                    .font(.system(.callout, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
            }
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 6))
            HStack {
                Button("拷贝输出") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(result.output, forType: .string)
                }
                Spacer()
                Button("关闭") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding()
        .frame(width: 600, height: 480)
    }
}
