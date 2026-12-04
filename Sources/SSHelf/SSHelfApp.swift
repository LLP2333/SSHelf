import AppKit
import SwiftUI

@main
struct SSHelfApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = AppModel.shared

    var body: some Scene {
        Window("SSHelf", id: "main") {
            ContentView()
                .environment(model)
                .tint(.brand)
                .frame(minWidth: 820, minHeight: 520)
        }
        .defaultSize(width: 1000, height: 660)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("新建主机…") { model.isAddingHost = true }
                    .keyboardShortcut("n")
            }
            CommandGroup(replacing: .saveItem) {
                Button("保存…") { model.isReviewingSave = true }
                    .keyboardShortcut("s")
                    .disabled(!model.hasUnsavedChanges)
                Button("重新读取") { model.requestRevert() }
                    .keyboardShortcut("r")
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Needed when launched as a bare executable (swift run) instead of an .app bundle.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    @MainActor
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let model = AppModel.shared
        guard model.hasUnsavedChanges else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = "有未保存的修改"
        alert.informativeText = model.dirtyFiles.map(\.displayName).joined(separator: "、") + " 还没有保存。"
        alert.addButton(withTitle: "保存后退出")
        alert.addButton(withTitle: "取消")
        alert.addButton(withTitle: "不保存")
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            model.save()
            return model.hasUnsavedChanges ? .terminateCancel : .terminateNow
        case .alertThirdButtonReturn:
            return .terminateNow
        default:
            return .terminateCancel
        }
    }
}
