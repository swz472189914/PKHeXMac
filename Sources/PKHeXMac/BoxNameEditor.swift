import SwiftUI

struct BoxNameEditor: View {
    @ObservedObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @FocusState private var focused: Bool

    private var valid: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && name.utf16.count <= 32 &&
            !name.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("重命名盒子").font(.headline)
            TextField("盒子名称", text: $name).textFieldStyle(.roundedBorder).focused($focused)
                .disabled(model.busy)
            Text("名称长度与字符限制由当前游戏校验。修改只应用到内存，可撤销。")
                .font(.system(size: 11)).foregroundStyle(.secondary)
            HStack {
                if model.busy { ProgressView().controlSize(.small) }
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction).disabled(model.busy)
                Button("应用名称") { model.renameBox(name) { dismiss() } }
                    .keyboardShortcut(.defaultAction).disabled(!valid || model.busy)
            }
        }.padding(24).frame(width: 360)
            .onAppear { name = model.boxName; focused = true }
            .interactiveDismissDisabled(model.busy)
            .alert("名称未修改", isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) {
                Button("好", role: .cancel) { model.error = nil }
            } message: { Text(model.error ?? "") }
    }
}
