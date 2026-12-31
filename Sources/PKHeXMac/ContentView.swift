import SwiftUI

struct ContentView: View {
    @ObservedObject var model: AppModel
    let delegate: AppDelegate

    var body: some View {
        VStack(spacing: 0) {
            if let overview = model.overview {
                HStack(spacing: 0) {
                    sidebar(overview).frame(width: 205)
                    Divider()
                    workspace(overview).frame(maxWidth: .infinity, maxHeight: .infinity)
                    Divider()
                    InspectorView(model: model).frame(width: 320)
                }
            } else {
                welcome.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Divider()
            statusBar
        }
        .background(Theme.canvas)
        .tint(Theme.accent)
        .background(WindowObserver(delegate: delegate).frame(width: 0, height: 0))
        .toolbar {
            ToolbarItem(placement: .navigation) {
                HStack(spacing: 8) {
                    Text("PKHeX").font(.system(size: 15, weight: .bold, design: .rounded))
                    Text("MAC PREVIEW").font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.secondary).padding(.horizontal, 6).padding(.vertical, 3)
                        .background(.quaternary, in: RoundedRectangle(cornerRadius: 4))
                }
            }
            ToolbarItemGroup(placement: .primaryAction) {
                Button(action: model.undo) { Label("撤销已应用修改", systemImage: "arrow.uturn.backward") }
                    .help("撤销已应用修改 · ⌥⌘Z").disabled(!model.canUndo)
                Button(action: model.redo) { Label("重做已应用修改", systemImage: "arrow.uturn.forward") }
                    .help("重做已应用修改 · ⇧⌥⌘Z").disabled(!model.canRedo)
                Button(action: model.openPanel) { Label("打开存档", systemImage: "folder") }
                    .help("打开已解密的存档 · ⌘O").disabled(model.busy)
                Button(action: model.exportPanel) { Label("另存为", systemImage: "square.and.arrow.down") }
                    .help(model.hasDraftChanges ? "先应用当前编辑，再另存为" : "另存为新文件 · ⌘S")
                    .disabled(!model.canExport)
            }
        }
        .sheet(isPresented: $model.showingBoxNameEditor) { BoxNameEditor(model: model) }
        .sheet(isPresented: $model.showingRearrange) { BoxSlotEditor(model: model) }
        .sheet(isPresented: $model.showingRecovery) { RecoveryEditor(model: model) }
        .sheet(isPresented: $model.showingBatchEditor) { BatchEditor(model: model) }
        .sheet(isPresented: $model.showingTrainerEditor) { TrainerEditor(model: model) }
        .sheet(isPresented: $model.showingInventory) { InventoryEditor(model: model) }
        .sheet(isPresented: $model.showingDex) { DexEditor(model: model) }
        .alert("操作未完成", isPresented: Binding(get: { model.error != nil && !model.hasPresentedSheet }, set: { if !$0 { model.error = nil } })) {
            Button("好", role: .cancel) { model.error = nil }
        } message: { Text(model.error ?? "") }
    }

    private var welcome: some View {
        VStack(spacing: 24) {
            ZStack {
                RoundedRectangle(cornerRadius: 30).fill(Theme.accent.opacity(0.08)).frame(width: 124, height: 124)
                Image(systemName: "square.grid.3x3.fill").font(.system(size: 52, weight: .light)).foregroundStyle(Theme.accent)
            }
            VStack(spacing: 10) {
                Text("你的宝可梦，在 Mac 上。")
                    .font(.system(size: 32, weight: .semibold, design: .rounded))
                Text("原生 SwiftUI 界面，熟悉的 PKHeX 核心。\n打开存档，从你的队伍和盒子开始。")
                    .font(.system(size: 14)).foregroundStyle(.secondary).multilineTextAlignment(.center).lineSpacing(5)
            }
            HStack(spacing: 12) {
                Button(action: model.openPanel) { Label("打开存档…", systemImage: "folder") }
                    .buttonStyle(.borderedProminent).controlSize(.large)
                Button("先看看演示", action: model.loadDemo).buttonStyle(.bordered).controlSize(.large)
            }.disabled(model.busy)
            HStack(spacing: 22) {
                Label("本机处理", systemImage: "desktopcomputer")
                Label("原文件只读", systemImage: "lock.shield")
                Label("另存为新文件", systemImage: "doc.badge.plus")
            }.font(.system(size: 11)).foregroundStyle(.secondary).padding(.top, 8)
            Text("非官方预览版 · 基于 kwsch/PKHeX · GPL-3.0-or-later")
                .font(.system(size: 10)).foregroundStyle(.tertiary).padding(.top, 16)
        }.padding(40)
    }

    private func sidebar(_ overview: SaveOverview) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 13) {
                Label(overview.isDemo ? "演示工作区" : "当前存档", systemImage: overview.isDemo ? "sparkles" : "doc")
                    .font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                Text(overview.game).font(.system(size: 23, weight: .semibold, design: .rounded))
                HStack(spacing: 8) {
                    Image(systemName: "person.crop.circle.fill").font(.system(size: 25)).foregroundStyle(Theme.accent.opacity(0.6))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(overview.trainer.isEmpty ? "训练家" : overview.trainer).font(.system(size: 12, weight: .medium))
                        Text("ID \(String(overview.trainerId))").font(.system(size: 10, design: .monospaced)).foregroundStyle(.secondary)
                    }
                }
                Text("第 \(overview.generation) 世代  ·  \(overview.playTime)")
                    .font(.system(size: 10)).foregroundStyle(.secondary)
                Text("金钱 \(overview.profile.money)").font(.system(size: 10, design: .monospaced)).foregroundStyle(.secondary)
                Button("训练家资料…") { model.showingTrainerEditor = true }.font(.system(size: 11)).disabled(!model.canEditTrainer)
            }.padding(20)
            Divider().padding(.horizontal, 16)
            ScrollView {
                VStack(alignment: .leading, spacing: 5) {
                    Text("队伍").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                        .padding(.horizontal, 10).padding(.top, 12).padding(.bottom, 5)
                    if overview.partyCount > 0 {
                        sidebarRow("我的队伍", icon: "person.3", count: overview.partyCount, id: -1)
                    } else {
                        Text("没有队伍数据").font(.system(size: 11)).foregroundStyle(.tertiary).padding(10)
                    }
                    Text("宝可梦盒子").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                        .padding(.horizontal, 10).padding(.top, 17).padding(.bottom, 5)
                    ForEach(overview.boxes) { box in
                        sidebarRow(box.name, icon: "square.grid.2x2", count: box.count, id: box.id)
                    }
                }.padding(.horizontal, 10).padding(.bottom, 16)
            }
            Divider()
            VStack(alignment: .leading, spacing: 5) {
                Label("原文件只读", systemImage: "lock.shield").font(.system(size: 11, weight: .medium))
                Text(overview.fileName).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }.padding(16)
        }.background(Theme.sidebar)
    }

    private func sidebarRow(_ title: String, icon: String, count: Int, id: Int) -> some View {
        Button { model.selectBox(id) } label: {
            HStack(spacing: 9) {
                Image(systemName: icon).font(.system(size: 12)).frame(width: 16)
                Text(title).font(.system(size: 12)).lineLimit(1)
                Spacer(minLength: 2)
                Text("\(count)").font(.system(size: 10, design: .monospaced)).foregroundStyle(.secondary)
            }
            .foregroundStyle(model.selectedBox == id ? Theme.accent : .primary)
            .padding(.horizontal, 10).padding(.vertical, 9)
            .background(model.selectedBox == id ? Theme.accent.opacity(0.10) : .clear, in: RoundedRectangle(cornerRadius: 7))
            .contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(model.busy)
        .accessibilityLabel("\(title)，\(count) 只宝可梦")
    }

    private func workspace(_ overview: SaveOverview) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 15) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(model.selectedBox == -1 ? "PARTY" : String(format: "BOX %02d", model.selectedBox + 1))
                            .font(.system(size: 10, weight: .semibold, design: .monospaced)).foregroundStyle(Theme.accent)
                        Text(model.boxName).font(.system(size: 26, weight: .semibold, design: .rounded))
                        Text("\(model.contents?.slots.filter(\.occupied).count ?? 0) 只宝可梦 · 点击查看详情")
                            .font(.system(size: 12)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if model.selectedBox >= 0 {
                        HStack(spacing: 2) {
                            Button { model.showingBoxNameEditor = true } label: { Image(systemName: "pencil") }
                                .help("重命名当前盒子").disabled(!model.canRenameBox)
                            Button { model.selectBox(model.selectedBox - 1) } label: { Image(systemName: "chevron.left") }
                                .disabled(model.selectedBox == 0 || model.busy)
                            Button { model.selectBox(model.selectedBox + 1) } label: { Image(systemName: "chevron.right") }
                                .disabled(model.selectedBox >= overview.boxes.count - 1 || model.busy)
                        }.buttonStyle(.borderless).padding(6).background(Theme.card, in: RoundedRectangle(cornerRadius: 8))
                    }
                }
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("在当前盒子搜索名称或图鉴编号", text: $model.search).textFieldStyle(.plain)
                    if !model.search.isEmpty {
                        Button { model.search = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                            .buttonStyle(.plain).accessibilityLabel("清除搜索")
                    }
                }.font(.system(size: 12)).padding(10)
                    .background(Theme.sidebar, in: RoundedRectangle(cornerRadius: 8))
                if model.selectedBox >= 0 {
                    HStack {
                        Button("选中可见", action: model.selectVisibleBatchSlots).disabled(!model.canSelectBatch)
                        Button("清空") { model.selectedBatchSlots.removeAll() }.disabled(model.busy || model.selectedBatchSlots.isEmpty)
                        Text("已选 \(model.selectedBatchSlots.count) 只").foregroundStyle(.secondary)
                        Spacer()
                        Button("批量编辑…") { model.showingBatchEditor = true }.disabled(!model.canBatchEdit)
                    }.font(.system(size: 11))
                }
                if overview.isDemo {
                    notice("演示模式：可体验编辑，不能导出或用于游戏。", icon: "sparkles", color: Theme.accent)
                } else if !overview.checksumsValid {
                    notice("原存档校验失败。建议核实文件并保留备份。", icon: "exclamationmark.triangle", color: .orange)
                }
            }.padding(24)
            Divider().padding(.horizontal, 24)
            ScrollView {
                if model.visibleSlots.isEmpty {
                    ContentUnavailableView(model.search.isEmpty ? "这里还没有宝可梦" : "没有匹配结果",
                        systemImage: model.search.isEmpty ? "tray" : "magnifyingglass")
                        .padding(.top, 90)
                } else {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 6), spacing: 12) {
                        ForEach(model.visibleSlots) { pokemon in
                            PokemonCell(pokemon: pokemon, selected: model.selectedSlot == pokemon.slot,
                                batchSelected: model.selectedBatchSlots.contains(pokemon.slot),
                                canBatchSelect: model.canSelectBatch && pokemon.occupied && pokemon.dataValid && !pokemon.locked,
                                toggleBatch: { model.toggleBatchSlot(pokemon) }, action: { model.selectSlot(pokemon.slot) })
                                .disabled(model.busy)
                        }
                    }.padding(24)
                }
            }
            HStack {
                Label("基础与能力编辑", systemImage: "slider.horizontal.3")
                Spacer()
                Text("⌘O 打开   ·   ⌘S 另存为")
            }.font(.system(size: 10)).foregroundStyle(.tertiary).padding(.horizontal, 24).padding(.vertical, 16)
        }
    }

    private func notice(_ text: String, icon: String, color: Color) -> some View {
        Label(text, systemImage: icon).font(.system(size: 11)).foregroundStyle(color)
            .padding(10).frame(maxWidth: .infinity, alignment: .leading)
            .background(color.opacity(0.07), in: RoundedRectangle(cornerRadius: 7))
    }

    private var statusBar: some View {
        HStack(spacing: 8) {
            if model.busy { ProgressView().controlSize(.mini).frame(width: 12, height: 12) }
            else { Circle().fill(model.hasUnsavedChanges ? .orange : Theme.accent).frame(width: 6, height: 6) }
            Text(model.busy ? "正在处理…" : model.status).lineLimit(1)
            Spacer()
            if model.hasUnsavedChanges { Text("未保存修改").foregroundStyle(.orange) }
            if let warning = model.history.safetyWarning {
                Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange).help(warning)
            }
            Text("SwiftUI + PKHeX.Core").foregroundStyle(.tertiary)
        }.font(.system(size: 10)).foregroundStyle(.secondary)
            .padding(.horizontal, 16).frame(height: 30).background(Theme.sidebar)
    }
}

struct PokemonCell: View {
    let pokemon: PokemonSummary
    let selected: Bool
    let batchSelected: Bool
    let canBatchSelect: Bool
    let toggleBatch: () -> Void
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 2) {
                HStack {
                    Text(String(format: "%02d", pokemon.slot + 1)).font(.system(size: 9, design: .monospaced)).foregroundStyle(.tertiary)
                    Spacer()
                    if pokemon.locked { Image(systemName: "lock.fill").foregroundStyle(.secondary) }
                    else if pokemon.isShiny { Image(systemName: "sparkles").foregroundStyle(.orange) }
                }.font(.system(size: 9)).padding(.horizontal, 7).padding(.top, 7)
                if pokemon.occupied {
                    PokemonArtwork(pokemon: pokemon, size: 60)
                    Text(pokemon.speciesName).font(.system(size: 10, weight: .medium)).lineLimit(1)
                    Text("Lv. \(pokemon.level)").font(.system(size: 9, design: .monospaced)).foregroundStyle(.secondary)
                } else {
                    Image(systemName: "plus").font(.system(size: 13, weight: .light))
                        .foregroundStyle(.quaternary).frame(height: 60)
                    Text("空位").font(.system(size: 10)).foregroundStyle(.tertiary)
                    Text("—").font(.system(size: 9)).foregroundStyle(.quaternary)
                }
                Spacer(minLength: 6)
            }
            .frame(maxWidth: .infinity).frame(height: 114)
            .background(selected ? Theme.accent.opacity(0.09) : hovered ? Theme.sidebar : Theme.card.opacity(0.55),
                in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(selected ? Theme.accent.opacity(0.7) : Color.primary.opacity(0.06), lineWidth: selected ? 1.5 : 1))
            .contentShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain).onHover { hovered = $0 }
        .overlay(alignment: .bottomTrailing) {
            if canBatchSelect || batchSelected {
                Button(action: toggleBatch) {
                    Image(systemName: batchSelected ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(batchSelected ? Theme.accent : .secondary)
                        .background(Theme.card, in: Circle())
                }.buttonStyle(.plain).padding(6).disabled(!canBatchSelect)
                    .accessibilityLabel(batchSelected ? "取消批量选择\(pokemon.speciesName)" : "批量选择\(pokemon.speciesName)")
            }
        }
        .accessibilityLabel("位置 \(pokemon.slot + 1)，\(pokemon.speciesName)" + (pokemon.occupied ? "，等级 \(pokemon.level)" : ""))
        .help(pokemon.occupied ? "\(pokemon.nickname) · #\(pokemon.species)" : "空位置 · 支持的格式可导入宝可梦文件")
    }
}
