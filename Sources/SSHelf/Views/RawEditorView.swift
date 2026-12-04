import SwiftUI
import SSHConfigKit

/// Edit a whole file as plain text. Changes are parsed immediately, so the form view
/// and sidebar stay in sync.
struct RawEditorView: View {
    @Environment(AppModel.self) private var model
    @State private var fileID: UUID?

    private var file: ConfigFile? {
        fileID.flatMap(model.file) ?? model.selectedFile ?? model.mainFile
    }

    var body: some View {
        VStack(spacing: 0) {
            if let file {
                HStack {
                    if model.files.count > 1 {
                        Picker("文件", selection: Binding(get: { file.id }, set: { fileID = $0 })) {
                            ForEach(model.files) { f in Text(f.displayName).tag(f.id) }
                        }
                        .fixedSize()
                    } else {
                        Text(file.url.path).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if file.isDirty { Text("未保存").font(.caption).foregroundStyle(.orange) }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                Divider()
                TextEditor(text: Binding(
                    get: { file.text },
                    set: { model.setRawText($0, for: file) }
                ))
                .font(.system(size: 13, design: .monospaced))
                .autocorrectionDisabled()
                .scrollContentBackground(.hidden)
                .padding(8)
                .background(Color(nsColor: .textBackgroundColor))
            }
        }
        .navigationTitle("原文")
        .navigationSubtitle(file?.displayName ?? "")
    }
}
