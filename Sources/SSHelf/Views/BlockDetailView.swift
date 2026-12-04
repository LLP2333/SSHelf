import AppKit
import SwiftUI
import SSHConfigKit

/// Edits one `Host` / `Match` section (or the preamble) of a file.
struct BlockDetailView: View {
    @Environment(AppModel.self) private var model
    let file: ConfigFile
    let blockID: UUID

    @State private var showingAddOption = false
    @State private var showingRaw = false
    @State private var toolResult: ToolResult?
    @State private var lastTest: ToolResult?
    @State private var runningTool: String?
    @State private var testHost = ""

    /// Fields that get their own form row; only their first occurrence is shown there.
    private static let formKeys = ["HostName", "User", "Port", "IdentityFile", "ProxyJump", "ForwardAgent"]

    private var block: ConfigBlock { file.document.block(id: blockID) ?? ConfigBlock(kind: .preamble, header: nil) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                if !issues.isEmpty { issueList }
                if block.kind != .preamble {
                    basicCard
                    connectionCard
                }
                optionsCard
                rawCard
                footer
            }
            .textFieldStyle(.roundedBorder)
            .padding(24)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle(block.displayTitle)
        .navigationSubtitle(file.displayName)
        .sheet(item: $toolResult) { ToolResultView(result: $0) }
        .onAppear { testHost = block.isWildcard ? "" : (block.patterns.first ?? "") }
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .center, spacing: 14) {
            BlockIcon(block: block, size: 56)
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    Text(block.displayTitle)
                        .font(.title2.bold())
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Chip(text: file.displayName, systemImage: file.isExternal ? "arrow.up.forward.square" : "doc.text")
                }
                status
            }
            Spacer(minLength: 12)
            if canConnect {
                Button {
                    runTool("test") { await SSHTools.testConnection(host: targetHost, model: model) }
                } label: {
                    Label("测试连接", systemImage: "network")
                }
                .disabled(runningTool != nil)
                .help("用 BatchMode 尝试登录并立刻退出，不会询问密码")
                Button {
                    SSHTools.openInTerminal(host: targetHost)
                } label: {
                    Label("打开终端", systemImage: "terminal")
                }
                .buttonStyle(.borderedProminent)
                .help("在“终端”里运行 ssh \(targetHost)（使用已保存的配置）")
            }
        }
        .controlSize(.large)
    }

    @ViewBuilder private var status: some View {
        if runningTool == "test" {
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("正在测试连接…").foregroundStyle(.secondary)
            }
        } else if let test = lastTest {
            HStack(spacing: 6) {
                Label(test.succeeded ? "连接成功" : "连接失败",
                      systemImage: test.succeeded ? "checkmark.circle.fill" : "xmark.octagon.fill")
                    .foregroundStyle(test.succeeded ? .green : .red)
                Button("详情") { toolResult = test }
                    .buttonStyle(.link)
                    .controlSize(.small)
            }
        } else {
            switch block.kind {
            case .preamble:
                Text("写在所有 Host 之前，对每个连接都生效").foregroundStyle(.secondary)
            case .match:
                Text("满足条件时生效").foregroundStyle(.secondary)
            case .host where block.isWildcard:
                Text("通配规则，匹配到的主机都会使用这里的选项").foregroundStyle(.secondary)
            case .host:
                HStack(spacing: 6) {
                    Text(block.connectionSummary ?? "还没有填写 HostName")
                        .foregroundStyle(.secondary)
                    CopyCommandButton(command: "ssh \(targetHost)")
                }
            }
        }
    }

    private var issueList: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(issues, id: \.self) { Warning($0) }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.orange.opacity(0.25)))
    }

    // MARK: Cards

    private var basicCard: some View {
        Card("基本") {
            if block.kind == .host {
                FieldRow("Host", help: "连接时使用的别名，可写多个，用空格分隔；支持 * 和 ? 通配") {
                    TextField("", text: headerBinding, prompt: Text("别名，例如 prod-web"))
                }
            } else {
                FieldRow("Match", help: "匹配条件，例如 host *.corp exec \"…\"") {
                    TextField("", text: headerBinding, prompt: Text("条件，例如 host *.corp"))
                }
            }
            FieldRow("备注", help: "保存为 Host 上方的注释") {
                TextField("", text: noteBinding, prompt: Text("可选，写给自己看的说明"), axis: .vertical)
                    .lineLimit(1...4)
            }
        }
    }

    private var connectionCard: some View {
        Card("连接") {
            FieldRow("HostName", help: SSHKeywords.lookup("HostName")?.summary) {
                TextField("", text: binding("HostName"), prompt: Text("IP 或域名，例如 10.0.0.1"))
            }
            FieldRow("User", help: SSHKeywords.lookup("User")?.summary) {
                TextField("", text: binding("User"), prompt: Text("登录用户名"))
            }
            FieldRow("Port", help: SSHKeywords.lookup("Port")?.summary) {
                TextField("", text: binding("Port"), prompt: Text("22"))
                    .frame(width: 100)
            }
            FieldRow("IdentityFile", help: SSHKeywords.lookup("IdentityFile")?.summary) {
                HStack {
                    TextField("", text: binding("IdentityFile"), prompt: Text("~/.ssh/id_ed25519"))
                    Button("选择…", action: chooseIdentityFile)
                }
            }
            FieldRow("ProxyJump", help: SSHKeywords.lookup("ProxyJump")?.summary) {
                HStack {
                    TextField("", text: binding("ProxyJump"), prompt: Text("跳板机，例如 bastion"))
                    Menu("选择") {
                        let aliases = model.allHostAliases.filter { !block.patterns.contains($0) }
                        if aliases.isEmpty { Text("没有其他主机") }
                        ForEach(aliases, id: \.self) { alias in
                            Button(alias) { set("ProxyJump", alias) }
                        }
                    }
                    .fixedSize()
                }
            }
            FieldRow("ForwardAgent", help: SSHKeywords.lookup("ForwardAgent")?.summary) {
                Picker("", selection: binding("ForwardAgent")) {
                    Text("默认").tag("")
                    Text("yes").tag("yes")
                    Text("no").tag("no")
                    let current = block.firstValue(for: "ForwardAgent") ?? ""
                    if !["", "yes", "no"].contains(current) { Text(current).tag(current) }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .fixedSize()
            }
        }
    }

    private var optionsCard: some View {
        Card(block.kind == .preamble ? "全局选项" : "其他选项") {
            Button {
                showingAddOption = true
            } label: {
                Label("添加", systemImage: "plus")
            }
            .buttonStyle(.borderless)
            .popover(isPresented: $showingAddOption, arrowEdge: .bottom) {
                AddOptionView { key, value in
                    file.document.update(blockID) { $0.appendDirective(key: key, value: value) }
                }
            }
        } content: {
            let lines = otherOptionLines
            if lines.isEmpty {
                Text("没有其他选项，点击右上角「添加」来设置心跳、端口转发等。")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            ForEach(lines) { line in
                OptionRow(file: file, blockID: blockID, line: line)
            }
        }
    }

    private var rawCard: some View {
        Card("原文") {
            Button(showingRaw ? "收起" : "展开") {
                withAnimation(.snappy) { showingRaw.toggle() }
            }
            .buttonStyle(.borderless)
        } content: {
            if showingRaw {
                Text(block.allLines.map(\.raw).joined(separator: "\n"))
                    .font(.system(.callout, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Text("这一段在文件中的实际内容，共 \(block.allLines.count) 行")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            if block.kind != .preamble {
                if block.isWildcard {
                    TextField("", text: $testHost, prompt: Text("用于测试的主机名"))
                        .frame(width: 180)
                }
                Button {
                    runTool("effective") { await SSHTools.effectiveConfig(host: targetHost, model: model) }
                } label: {
                    Label("查看最终生效配置", systemImage: "doc.text.magnifyingglass")
                }
                .disabled(targetHost.isEmpty || runningTool != nil)
                .help("运行 ssh -G，显示合并所有规则之后实际使用的配置")
                if runningTool == "effective" { ProgressView().controlSize(.small) }
            }
            Spacer()
            if block.kind != .preamble {
                Button("复制主机") { model.duplicate(BlockRef(fileID: file.id, blockID: blockID)) }
                Button("删除", role: .destructive) { model.delete([BlockRef(fileID: file.id, blockID: blockID)]) }
            }
        }
    }

    // MARK: Helpers

    private var issues: [String] {
        var result: [String] = []
        if block.kind == .host {
            if block.patterns.isEmpty {
                result.append("Host 不能为空。")
            } else if let dup = duplicateAlias {
                result.append("别名 “\(dup)” 在前面已经出现过，ssh 只会使用最先匹配到的那一段。")
            }
        }
        if let port = block.firstValue(for: "Port"), !port.contains("%"),
           Int(port).map({ !(1...65535).contains($0) }) ?? true {
            result.append("端口应该是 1–65535 之间的数字。")
        }
        if let path = block.firstValue(for: "IdentityFile"), !identityFileExists(path) {
            result.append("找不到私钥文件 \(path)。")
        }
        if file.isExternal {
            result.append("这个文件在 ~/.ssh 之外，通常由其他应用生成，它们可能会覆盖你的修改。")
        }
        if file.isDirty && !file.isMain && block.kind != .preamble {
            result.append("这个文件的未保存修改不会反映在工具结果中，请先保存。")
        }
        return result
    }

    private var otherOptionLines: [ConfigLine] {
        if block.kind == .preamble { return block.directiveLines }
        let shownInForm = Set(Self.formKeys.compactMap { block.firstLineID(for: $0) })
        return block.directiveLines.filter { !shownInForm.contains($0.id) }
    }

    private var canConnect: Bool { block.kind == .host && !block.isWildcard && !targetHost.isEmpty }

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

    private func runTool(_ name: String, _ work: @escaping @MainActor () async -> ToolResult) {
        runningTool = name
        Task {
            let result = await work()
            runningTool = nil
            if name == "test" { lastTest = result } else { toolResult = result }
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

/// Shows `ssh alias` and copies it on click.
private struct CopyCommandButton: View {
    let command: String
    @State private var copied = false

    var body: some View {
        Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(command, forType: .string)
            copied = true
            Task {
                try? await Task.sleep(for: .seconds(1.5))
                copied = false
            }
        } label: {
            HStack(spacing: 4) {
                Text(command).font(.system(.caption, design: .monospaced))
                Image(systemName: copied ? "checkmark" : "doc.on.doc")
                    .font(.caption2)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Color.brand.opacity(0.1), in: Capsule())
            .foregroundStyle(Color.brand)
        }
        .buttonStyle(.plain)
        .help("拷贝命令")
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
            .frame(width: 200)

            TextField("", text: Binding(
                get: { directive.value },
                set: { v in file.document.update(blockID) { $0.updateLine(id: line.id, value: v) } }
            ), prompt: Text("值"))

            if let choices = SSHKeywords.lookup(directive.key)?.choices, !choices.isEmpty {
                Menu {
                    ForEach(choices, id: \.self) { c in
                        Button(c) { file.document.update(blockID) { $0.updateLine(id: line.id, value: c) } }
                    }
                } label: {
                    Image(systemName: "chevron.up.chevron.down")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("可选值")
            }

            Button {
                withAnimation(.snappy) {
                    _ = file.document.update(blockID) { $0.removeLine(id: line.id) }
                }
            } label: {
                Image(systemName: "minus.circle.fill")
                    .foregroundStyle(.secondary)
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
        TextField("", text: $text, prompt: Text("选项名"))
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
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                IconTile(symbol: "slider.horizontal.3", size: 30)
                Text("添加选项").font(.headline)
            }
            KeywordField(text: $key)
            if let k = SSHKeywords.lookup(key) {
                Text(k.summary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            TextField("", text: $value, prompt: Text("值"))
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
        .textFieldStyle(.roundedBorder)
        .padding(16)
        .frame(width: 320)
    }

    private func add() {
        let k = key.trimmingCharacters(in: .whitespaces)
        guard !k.isEmpty, !k.contains(" ") else { return }
        onAdd(SSHKeywords.canonical(k), value.trimmingCharacters(in: .whitespaces))
        dismiss()
    }
}

extension ToolResult: Identifiable {
    var id: String { command + output }
}

struct ToolResultView: View {
    let result: ToolResult
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                IconTile(symbol: result.succeeded ? "checkmark" : "xmark",
                         style: result.succeeded ? .brand : .yellow, size: 40)
                VStack(alignment: .leading, spacing: 3) {
                    Text(result.title).font(.title3.bold())
                    Text(result.command)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .lineLimit(2)
                }
            }
            GroupBox {
                ScrollView {
                    Text(result.output.isEmpty ? "（无输出）" : result.output)
                        .font(.system(.callout, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(6)
                }
            }
            HStack {
                Button("拷贝输出") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(result.output, forType: .string)
                }
                Spacer()
                Button("完成") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 620, height: 500)
    }
}
