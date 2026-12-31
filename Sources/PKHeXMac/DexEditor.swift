import SwiftUI

struct DexEditor: View {
    @ObservedObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var selected: Int?
    @State private var query = ""
    @State private var seen = false
    @State private var caught = false
    private var entry: DexEntry? { model.dex?.entries.first(where: { $0.id == selected }) }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("图鉴").font(.headline)
            Text("Emerald / XY / BDSP 基础已见、已捕获标记可编辑；不修改形态记录、研究等级或奖励，其他格式只读。")
                .font(.system(size: 11)).foregroundStyle(.secondary)
            TextField("搜索名称或编号", text: $query)
            List((model.dex?.entries ?? []).filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) || String($0.id).contains(query) }, selection: $selected) { value in
                HStack { Text("#\(value.id)").foregroundStyle(.secondary); Text(value.name); Spacer(); Text(value.caught ? "已捕获" : value.seen ? "已见" : "未见") }.tag(value.id)
            }.frame(height: 280)
            if let entry {
                HStack { Text(entry.name); Toggle("已见", isOn: $seen); Toggle("已捕获", isOn: $caught) }.disabled(model.dex?.canEdit != true)
                Text("取消已见会同时取消已捕获标记。").font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                Spacer(); Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("应用状态") { if let selected { model.updateDex(species: selected, seen: seen, caught: caught) } }
                    .disabled(entry == nil || model.dex?.canEdit != true)
            }
        }.padding(24).frame(width: 540).textFieldStyle(.roundedBorder).disabled(model.busy).interactiveDismissDisabled(model.busy)
            .onChange(of: selected) { _, _ in seen = entry?.seen ?? false; caught = entry?.caught ?? false }
            .onChange(of: caught) { _, value in if value { seen = true } }
            .onChange(of: seen) { _, value in if !value { caught = false } }
            .alert("图鉴未修改", isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) {
                Button("好", role: .cancel) { model.error = nil }
            } message: { Text(model.error ?? "") }
    }
}
