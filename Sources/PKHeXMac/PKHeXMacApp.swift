import AppKit
import SwiftUI

@main
struct PKHeXMacApp: App {
    @StateObject private var model = AppModel()
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Window("PKHeX for Mac", id: "main") {
            ContentView(model: model, delegate: delegate)
                .frame(minWidth: 1100, minHeight: 720)
                .onAppear {
                    delegate.model = model
                    NSApp.setActivationPolicy(.regular)
                    model.checkRecoveryOnLaunch()
                }
                .onOpenURL { model.open($0) }
        }
        .defaultSize(width: 1240, height: 820)
        .windowStyle(.titleBar)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("打开存档…", action: model.openPanel)
                    .keyboardShortcut("o").disabled(model.busy)
                Button("打开演示", action: model.loadDemo).disabled(model.busy)
                Button("训练家资料…") { model.showingTrainerEditor = true }.disabled(!model.canEditTrainer)
                Button("背包…", action: model.openInventory).disabled(!model.canOpenSaveEditor)
                Button("图鉴…", action: model.openDex).disabled(!model.canOpenSaveEditor)
                Divider()
                Button("恢复未保存的修改…", action: model.showRecoveryRecords).disabled(!model.canUseSafety)
                Button("显示备份与恢复文件夹", action: model.showSafetyFolder).disabled(!model.canUseSafety)
            }
            CommandGroup(replacing: .saveItem) {
                Button("另存为新存档…", action: model.exportPanel)
                    .keyboardShortcut("s").disabled(!model.canExport)
                Button("应用当前编辑", action: model.apply)
                    .keyboardShortcut("s", modifiers: [.command, .shift]).disabled(!model.canApply)
                Divider()
                Button("导入单只宝可梦…", action: model.importEntityPanel)
                    .keyboardShortcut("i").disabled(!model.canImportEntity)
                Button("导出单只宝可梦…", action: model.exportEntityPanel)
                    .keyboardShortcut("e", modifiers: [.command, .shift]).disabled(!model.canExportEntity)
            }
            CommandGroup(after: .undoRedo) {
                Divider()
                Button("撤销已应用修改", action: model.undo)
                    .keyboardShortcut("z", modifiers: [.command, .option]).disabled(!model.canUndo)
                Button("重做已应用修改", action: model.redo)
                    .keyboardShortcut("z", modifiers: [.command, .option, .shift]).disabled(!model.canRedo)
            }
            CommandGroup(replacing: .appInfo) {
                Button("关于 PKHeX for Mac") {
                    NSApp.orderFrontStandardAboutPanel(options: [
                        .applicationName: "PKHeX for Mac",
                        .applicationVersion: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "Development",
                        .credits: NSAttributedString(string: "非官方 SwiftUI 客户端\n基于 kwsch/PKHeX · GPL-3.0-or-later\n所有处理均在本机完成")
                    ])
                }
            }
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    weak var model: AppModel?

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let model else { return .terminateNow }
        guard !model.busy, !model.hasPresentedSheet, model.confirmDiscard(all: true) else { return .terminateCancel }
        return model.discardChangesForClose() ? .terminateNow : .terminateCancel
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard let model else { return true }
        guard !model.busy, !model.hasPresentedSheet, model.confirmDiscard(all: true) else { return false }
        // The quit callback need not ask twice after an approved window close.
        return model.discardChangesForClose()
    }
}

struct WindowObserver: NSViewRepresentable {
    let delegate: AppDelegate
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            view.window?.delegate = delegate
        }
        return view
    }
    func updateNSView(_ nsView: NSView, context: Context) {}
}
