import SwiftUI

struct InventoryEditor: View {
    @ObservedObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var pouchId = 0
    @State private var rowId: Int?
    @State private var itemId = 0
    @State private var count = 0
    @State private var query = ""
    @State private var showEmpty = false
    @State private var confirmed = false
    private var pouch: BagPouch? { model.inventory?.pouches.first(where: { $0.id == pouchId }) }
    private var row: BagRow? { pouch?.rows.first(where: { $0.slot == rowId }) }
    private var rows: [BagRow] { (pouch?.rows ?? []).filter { (showEmpty || $0.itemId != 0) && (query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) || String($0.itemId).contains(query)) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("背包").font(.headline)
            Text("Emerald / XY 可编辑普通分类；其他格式和重要道具只读。只改道具记录，不改变剧情标志。")
                .font(.system(size: 11)).foregroundStyle(.secondary)
            Picker("分类", selection: $pouchId) { ForEach(model.inventory?.pouches ?? []) { Text($0.name + ($0.canEdit ? "" : "（只读）")).tag($0.id) } }
            HStack { TextField("搜索道具", text: $query); Toggle("显示空位", isOn: $showEmpty) }
            List(rows, selection: $rowId) { value in
                HStack { Text("\(value.slot + 1)").foregroundStyle(.secondary); Text(value.name); Spacer(); Text("× \(value.count)").monospacedDigit() }.tag(value.slot)
            }.frame(height: 220)
            if let row {
                HStack {
                    OptionPicker(title: "选择道具", options: (pouch?.options ?? []).map { EditorOption(id: $0.id, name: $0.name) } + [EditorOption(id: 0, name: "无")], selection: $itemId, fallbackName: row.name)
                    TextField("数量", value: $count, format: .number.grouping(.never)).frame(width: 70)
                }.disabled(pouch?.canEdit != true)
                if count == 0 && row.itemId != 0 { Toggle("确认删除所选道具", isOn: $confirmed) }
                Text("所选道具数量上限：\(pouch?.options.first(where: { $0.id == itemId })?.maxCount ?? 0)").font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                Spacer()
                Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("应用道具") { if let rowId { model.updateInventory(pouch: pouchId, row: rowId, item: itemId, count: count, confirmed: confirmed) } }
                    .disabled(row == nil || pouch?.canEdit != true || count < 0 || (count == 0 && row?.itemId != 0 && !confirmed))
            }
        }.padding(24).frame(width: 540).textFieldStyle(.roundedBorder).disabled(model.busy).interactiveDismissDisabled(model.busy)
            .onAppear { pouchId = model.inventory?.pouches.first?.id ?? 0 }
            .onChange(of: pouchId) { _, _ in rowId = nil; confirmed = false }
            .onChange(of: rowId) { _, _ in itemId = row?.itemId ?? 0; count = row?.count ?? 0; confirmed = false }
            .onChange(of: itemId) { _, _ in confirmed = false; if itemId == 0 { count = 0 } }
            .onChange(of: count) { _, _ in confirmed = false }
            .alert("道具未修改", isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) {
                Button("好", role: .cancel) { model.error = nil }
            } message: { Text(model.error ?? "") }
    }
}
