import SwiftUI

struct BatchEditor: View {
    @ObservedObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var value = BatchDraft()
    @State private var confirmed = false
    private let statNames = ["HP", "攻击", "防御", "特攻", "特防", "速度"]
    private var generation: Int { model.overview?.generation ?? 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("批量编辑 \(model.selectedBatchSlots.count) 只宝可梦").font(.headline)
            Text("只覆盖勾选字段；任何位置失败都不会部分应用。切换搜索会清空选择，选中可见只选择当前显示的有效宝可梦。")
                .font(.system(size: 11)).foregroundStyle(.secondary)
            HStack {
                Toggle("等级", isOn: $value.editLevel)
                TextField("等级", value: $value.level, format: .number.grouping(.never))
                    .frame(width: 70).disabled(!value.editLevel)
                Toggle("亲密度", isOn: $value.editFriendship).disabled(generation == 1)
                TextField("亲密度", value: $value.friendship, format: .number.grouping(.never))
                    .frame(width: 70).disabled(!value.editFriendship)
            }
            HStack {
                Toggle("覆盖个体值", isOn: $value.editIVs).disabled(generation < 3)
                Toggle("覆盖努力值", isOn: $value.editEVs)
                    .disabled(generation < 3 || ["pb7", "pa8"].contains(model.overview?.entityExtension ?? ""))
            }
            ForEach(0..<6, id: \.self) { index in
                HStack {
                    Text(statNames[index]).frame(width: 50, alignment: .leading)
                    Spacer()
                    StatValueEditor(title: "\(statNames[index])个体值", value: $value.ivs[index], maximum: 31).disabled(!value.editIVs)
                    StatValueEditor(title: "\(statNames[index])努力值", value: $value.evs[index], maximum: generation >= 6 ? 252 : 255).disabled(!value.editEVs)
                }
            }
            if let error = value.validationError(generation: generation) {
                Text(error).font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Text("应用后按每只宝可梦检查合法性；整批修改占一条撤销历史，保存失败不会覆盖原存档。")
                .font(.system(size: 11)).foregroundStyle(.secondary)
            Toggle("确认覆盖所选宝可梦的指定字段", isOn: $confirmed).font(.system(size: 11))
            HStack {
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("应用批量修改") { model.applyBatch(value, confirmed: confirmed) { dismiss() } }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!confirmed || value.validationError(generation: generation) != nil || !model.canBatchEdit)
            }
        }.textFieldStyle(.roundedBorder).font(.system(size: 12)).padding(24).frame(width: 460)
            .disabled(model.busy).interactiveDismissDisabled(model.busy)
            .onChange(of: value) { _, _ in confirmed = false }
            .alert("整批修改未应用", isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) {
                Button("好", role: .cancel) { model.error = nil }
            } message: { Text(model.error ?? "") }
    }
}
