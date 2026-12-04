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
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                // Keep scrolled content out from under the transparent toolbar.
                .clipped()
                .background(Color.page.ignoresSafeArea())
                .toolbarBackground(.hidden, for: .windowToolbar)
                .safeAreaInset(edge: .top, spacing: 0) { conflictBanners }
                .overlay(alignment: .bottom) { toast }
        }
        .toolbar { toolbar }
        .sheet(isPresented: $model.isReviewingSave) { SaveReviewView() }
        .sheet(isPresented: $model.isAddingHost) { NewHostView() }
        .confirmationDialog("放弃未保存的修改？", isPresented: $model.isConfirmingRevert) {
            Button("放弃修改", role: .destructive) { model.revertAll() }
            Button("取消", role: .cancel) {}
        } message: {
            Text(model.dirtyFiles.map(\.displayName).joined(separator: "、") + " 的修改会丢失，并重新读取磁盘上的文件。")
        }
        .alert("出错了", isPresented: Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })) {
            Button("好") {}
        } message: {
            Text(model.errorMessage ?? "")
        }
        .task(id: model.statusMessage) {
            guard model.statusMessage != nil else { return }
            try? await Task.sleep(for: .seconds(2.5))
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
            if model.hasUnsavedChanges {
                Button { model.requestRevert() } label: {
                    Label("放弃修改", systemImage: "arrow.uturn.backward")
                }
                .help("放弃所有未保存的修改 (⌘R)")
            } else {
                Button { model.requestRevert() } label: {
                    Label("重新读取", systemImage: "arrow.clockwise")
                }
                .help("重新读取磁盘上的配置文件 (⌘R)")
            }
            Button { model.isReviewingSave = true } label: {
                Text(model.hasUnsavedChanges ? "保存修改" : "已保存")
                    .padding(.horizontal, 4)
            }
            .buttonStyle(.borderedProminent)
            .disabled(!model.hasUnsavedChanges)
            .help("检查改动后写入配置文件 (⌘S)")
        }
    }

    /// Shown above the detail when a file changed on disk while we have edits.
    @ViewBuilder private var conflictBanners: some View {
        let conflicts = model.files.filter(\.hasExternalChange)
        if !conflicts.isEmpty {
            VStack(spacing: 8) {
                ForEach(conflicts) { file in
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        Text("\(file.displayName) 被其他程序修改了，而你还有未保存的改动。")
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        Button("载入磁盘版本") {
                            do { try file.revertToDisk() } catch { model.errorMessage = error.localizedDescription }
                        }
                        Button("保留我的修改") { file.acceptExternalChangeKeepingEdits() }
                    }
                    .font(.callout)
                    .padding(10)
                    .background(Color.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.orange.opacity(0.3)))
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
        }
    }

    /// Short confirmation floating at the bottom of the detail, then fading out.
    @ViewBuilder private var toast: some View {
        Group {
            if let message = model.statusMessage {
                Label(message, systemImage: "checkmark.circle.fill")
                    .font(.callout.weight(.medium))
                    .symbolRenderingMode(.multicolor)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.regularMaterial, in: Capsule())
                    .overlay(Capsule().strokeBorder(.separator))
                    .shadow(color: .black.opacity(0.12), radius: 8, y: 3)
                    .padding(.bottom, 20)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy, value: model.statusMessage)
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
