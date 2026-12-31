import SwiftUI

struct RecoveryEditor: View {
    @ObservedObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var selected: String?
    @State private var confirmingDelete = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("恢复未保存的修改").font(.headline)
            Text("只恢复已点击“应用”的修改，不恢复未应用的表单或撤销历史。原存档不被覆盖，恢复后请另存。运行中窗口的记录不会列出。")
                .font(.system(size: 11)).foregroundStyle(.secondary)
            if model.recoveryRecords.isEmpty {
                ContentUnavailableView("没有可恢复的记录", systemImage: "clock.arrow.circlepath")
            } else {
                List(model.recoveryRecords, selection: $selected) { record in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(record.fileName).font(.system(size: 12, weight: .medium))
                        Text(record.savedAt).font(.system(size: 10, design: .monospaced)).foregroundStyle(.secondary)
                    }.tag(record.id)
                }
            }
            HStack {
                Button("删除所选记录…") { confirmingDelete = true }.disabled(selected == nil || model.busy)
                Spacer()
                Button("暂不恢复") { dismiss() }.keyboardShortcut(.cancelAction).disabled(model.busy)
                Button("恢复") {
                    if let selected { model.restoreRecovery(selected) { dismiss() } }
                }.keyboardShortcut(.defaultAction).disabled(selected == nil || model.busy)
            }
        }.padding(24).frame(width: 540, height: 380).interactiveDismissDisabled(model.busy)
            .confirmationDialog("永久删除所选恢复记录？原始备份不会删除。", isPresented: $confirmingDelete) {
                Button("删除恢复记录", role: .destructive) { if let selected { model.deleteRecovery(selected); self.selected = nil } }
            }
            .alert("恢复操作未完成", isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) {
                Button("好", role: .cancel) { model.error = nil }
            } message: { Text(model.error ?? "") }
    }
}
