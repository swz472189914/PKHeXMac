import SwiftUI

struct BoxSlotEditor: View {
    @ObservedObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var targetBox: Int
    @State private var targetSlot = 0
    @State private var contents: BoxContents?
    @State private var confirmed = false
    @State private var error: String?

    init(model: AppModel) {
        self.model = model
        _targetBox = State(initialValue: model.selectedBox)
    }

    private var target: PokemonSummary? { contents?.slots.first(where: { $0.slot == targetSlot }) }
    private var appendParty: Bool { targetBox == -1 && targetSlot == model.overview?.partyCount && model.selectedBox >= 0 && targetSlot < 6 }
    private var ready: Bool {
        contents?.box == targetBox && (target?.locked == false || appendParty) && !model.busy &&
            (targetBox != model.selectedBox || targetSlot != model.selectedSlot) &&
            (target?.occupied == false || appendParty || confirmed)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("移动 / 交换宝可梦").font(.headline)
            Text("来源：\(model.boxName) · 位置 \((model.selectedSlot ?? 0) + 1) · \(model.detail?.pokemon.speciesName ?? "")")
                .font(.system(size: 11)).foregroundStyle(.secondary)
            Picker("目标盒子", selection: $targetBox) {
                if model.overview?.canTransferParty == true { Text("我的队伍").tag(-1) }
                ForEach(model.overview?.boxes ?? []) { Text($0.name).tag($0.id) }
            }
            if contents?.box == targetBox {
                Picker("目标位置", selection: $targetSlot) {
                    ForEach(contents?.slots ?? []) { Text("\($0.slot + 1) · \($0.speciesName)" + ($0.locked ? "（锁定）" : "")).tag($0.slot) }
                    if targetBox == -1, model.selectedBox >= 0, let count = model.overview?.partyCount, count < 6 {
                        Text("\(count + 1) · 新增队员").tag(count)
                    }
                }
                if target?.occupied == true {
                    Toggle("确认与目标宝可梦交换位置（不会删除）", isOn: $confirmed).font(.system(size: 11))
                } else {
                    Text("空位：移动后来源变为空位。队伍入盒/入队按游戏规则调整状态，可撤销。")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                }
            } else { ProgressView().controlSize(.small) }
            if let error { Text(error).font(.system(size: 11)).foregroundStyle(.red) }
            HStack {
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(target?.occupied == true ? "交换位置" : "移动到空位") {
                    model.rearrange(toBox: targetBox, slot: targetSlot, confirmed: confirmed) { dismiss() }
                }.keyboardShortcut(.defaultAction).disabled(!ready)
            }
        }.padding(24).frame(width: 420).disabled(model.busy).interactiveDismissDisabled(model.busy)
            .onChange(of: targetBox) { _, _ in confirmed = false; targetSlot = 0 }
            .onChange(of: targetSlot) { _, _ in confirmed = false }
            .task(id: targetBox) {
                let box = targetBox
                error = nil
                do {
                    let value = try await model.previewBox(box)
                    if !Task.isCancelled && targetBox == box { contents = value }
                } catch {
                    if !Task.isCancelled { self.error = error.localizedDescription }
                }
            }
            .alert("位置未修改", isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) {
                Button("好", role: .cancel) { model.error = nil }
            } message: { Text(model.error ?? "") }
    }
}
