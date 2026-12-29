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
            }
            CommandGroup(replacing: .saveItem) {
                Button("另存为新存档…", action: model.exportPanel)
                    .keyboardShortcut("s").disabled(!model.canExport)
                Button("应用当前编辑", action: model.apply)
                    .keyboardShortcut("s", modifiers: [.command, .shift]).disabled(!model.canApply)
            }
            CommandGroup(replacing: .appInfo) {
                Button("关于 PKHeX for Mac") {
                    NSApp.orderFrontStandardAboutPanel(options: [
                        .applicationName: "PKHeX for Mac · Preview",
                        .applicationVersion: "0.1.0",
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
        return !model.busy && model.confirmDiscard(all: true) ? .terminateNow : .terminateCancel
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard let model else { return true }
        guard !model.busy, model.confirmDiscard(all: true) else { return false }
        // The quit callback need not ask twice after an approved window close.
        model.resetDraft()
        model.hasAppliedChanges = false
        return true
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
