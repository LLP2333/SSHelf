import AppKit
import SwiftUI
import SSHConfigKit

struct ContentView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 220, ideal: 260, max: 400)
        } detail: {
            detail
        }
        .toolbar { toolbar }
        .safeAreaInset(edge: .top, spacing: 0) { banners }
        .sheet(isPresented: $model.isReviewingSave) { SaveReviewView() }
        .sheet(isPresented: $model.isAddingHost) { NewHostView() }
        .alert("出错了", isPresented: Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })) {
            Button("好") {}
        } message: {
            Text(model.errorMessage ?? "")
        }
        .task(id: model.statusMessage) {
            guard model.statusMessage != nil else { return }
            try? await Task.sleep(for: .seconds(3))
            model.statusMessage = nil
        }
    }

    @ViewBuilder private var detail: some View {
        if model.showRawEditor {
            RawEditorView()
        } else if let ref = model.selection, let file = model.file(ref.fileID), file.document.block(id: ref.blockID) != nil {
            BlockDetailView(file: file, blockID: ref.blockID)
                .id(ref)
        } else {
            EmptyStateView()
        }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        @Bindable var model = model
        ToolbarItem(placement: .navigation) {
            Button { model.isAddingHost = true } label: { Label("新建主机", systemImage: "plus") }
                .help("新建主机 (⌘N)")
        }
        ToolbarItem(placement: .principal) {
            Picker("视图", selection: $model.showRawEditor) {
                Text("表单").tag(false)
                Text("原文").tag(true)
            }
            .pickerStyle(.segmented)
            .frame(width: 140)
        }
        ToolbarItemGroup(placement: .primaryAction) {
            Button { model.revertAll() } label: { Label("重新载入", systemImage: "arrow.clockwise") }
                .help("丢弃未保存的修改，重新读取磁盘上的文件 (⌘R)")
            Button { model.isReviewingSave = true } label: { Label("保存", systemImage: "square.and.arrow.down") }
                .disabled(!model.hasUnsavedChanges)
                .help("检查改动并保存 (⌘S)")
        }
    }

    @ViewBuilder private var banners: some View {
        VStack(spacing: 0) {
            ForEach(model.files.filter(\.hasExternalChange)) { file in
                Banner(color: .orange) {
                    Image(systemName: "exclamationmark.triangle.fill")
                    Text("\(file.displayName) 在磁盘上被其他程序修改了，而你还有未保存的改动。")
                    Spacer()
                    Button("载入磁盘版本") {
                        do { try file.revertToDisk() } catch { model.errorMessage = error.localizedDescription }
                    }
                    Button("保留我的修改") { file.acceptExternalChangeKeepingEdits() }
                }
            }
            if let message = model.statusMessage {
                Banner(color: .green) {
                    Image(systemName: "checkmark.circle.fill")
                    Text(message)
                    Spacer()
                }
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.default, value: model.statusMessage)
    }
}

private struct Banner<Content: View>: View {
    let color: Color
    @ViewBuilder let content: Content

    var body: some View {
        HStack(spacing: 8) { content }
            .font(.callout)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(color.opacity(0.15))
            .overlay(alignment: .bottom) { Divider() }
    }
}

private struct EmptyStateView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 96, height: 96)
            Text("SSHelf").font(.title.bold())
            Text("\(hostCount) 个主机 · \(model.files.count) 个配置文件")
                .foregroundStyle(.secondary)
            HStack {
                Button("新建主机") { model.isAddingHost = true }
                    .buttonStyle(.borderedProminent)
                Button("编辑原文") { model.showRawEditor = true }
            }
            .controlSize(.large)
            .padding(.top, 4)
            Text("在左侧选择一个主机开始编辑")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var hostCount: Int {
        model.files.flatMap { $0.document.sections }.filter { $0.kind == .host && !$0.isWildcard }.count
    }
}
