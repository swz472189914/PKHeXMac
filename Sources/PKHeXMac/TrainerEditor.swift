import SwiftUI

struct TrainerEditor: View {
    @ObservedObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var value: TrainerDraft
    @State private var confirmedName = false

    init(model: AppModel) {
        self.model = model
        _value = State(initialValue: TrainerDraft(name: model.overview?.profile.name ?? "", money: Int(model.overview?.profile.money ?? 0)))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("训练家资料").font(.headline)
            if let profile = model.overview?.profile {
                LabeledContent("训练家名称") { TextField("名称", text: $value.name).frame(width: 200) }
                LabeledContent("训练家 ID（只读）") { Text(String(profile.trainerId)).monospacedDigit() }
                LabeledContent("金钱") { TextField("金钱", value: $value.money, format: .number.grouping(.never)).frame(width: 150) }
                Text("名称最多 \(profile.maxNameLength) 个 UTF-16 字符，金钱范围 0–\(profile.maxMoney)。修改只应用到内存，可撤销。")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                if value.name != profile.name {
                    Toggle("确认改名不会同步宝可梦的原训练家信息，可能改变归属判断", isOn: $confirmedName)
                        .font(.system(size: 11)).foregroundStyle(.orange)
                }
                if let error = value.validationError(for: profile) { Text(error).font(.system(size: 11)).foregroundStyle(.red) }
                HStack {
                    Spacer()
                    Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                    Button("应用资料") { model.updateTrainer(value, confirmedName: confirmedName) { dismiss() } }
                        .keyboardShortcut(.defaultAction)
                        .disabled(!model.canEditTrainer || value.validationError(for: profile) != nil ||
                            (value.name != profile.name && !confirmedName) || (value.name == profile.name && value.money == Int(profile.money)))
                }
            }
        }.padding(24).frame(width: 430).textFieldStyle(.roundedBorder).disabled(model.busy)
            .interactiveDismissDisabled(model.busy)
            .onChange(of: value.name) { _, _ in confirmedName = false }
            .alert("资料未修改", isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) {
                Button("好", role: .cancel) { model.error = nil }
            } message: { Text(model.error ?? "") }
    }
}
