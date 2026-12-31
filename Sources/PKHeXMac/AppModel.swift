import AppKit
import SwiftUI

@MainActor
final class AppModel: ObservableObject {
    @Published var overview: SaveOverview?
    @Published var contents: BoxContents?
    @Published var detail: PokemonDetail?
    @Published var draft: EditDraft?
    @Published var selectedBox = 0
    @Published var selectedSlot: Int?
    @Published var search = "" { didSet { if search != oldValue { selectedBatchSlots.removeAll() } } }
    @Published var busy = false
    @Published var history: HistoryState = .empty
    @Published var status = "就绪 · 所有处理均在本机完成"
    @Published var error: String?
    @Published var showingRearrange = false
    @Published var showingRecovery = false
    @Published var recoveryRecords: [RecoveryInfo] = []
    @Published var selectedBatchSlots: Set<Int> = []
    @Published var showingBatchEditor = false
    @Published var showingTrainerEditor = false
    @Published var showingBoxNameEditor = false
    @Published var showingInventory = false
    @Published var inventory: InventoryOverview?
    @Published var dex: DexOverview?
    @Published var showingDex = false
    private let bridge: CoreBridge
    private let safety: SafetyConfiguration?
    private var checkedRecovery = false

    init(bridge: CoreBridge? = nil, safety: SafetyConfiguration? = nil) {
        if let bridge { self.bridge = bridge; self.safety = safety }
        else {
            let configuration = safety ?? SafetyConfiguration()
            self.safety = configuration
            self.bridge = CoreBridge(safety: configuration)
        }
    }

    var canUseSafety: Bool { safety != nil && !busy }
    var canEditTrainer: Bool { !busy && !hasDraftChanges && overview?.profile.canEdit == true }
    var hasPresentedSheet: Bool { showingTrainerEditor || showingBoxNameEditor || showingBatchEditor || showingRearrange || showingRecovery || showingInventory || showingDex }
    var canOpenSaveEditor: Bool { overview != nil && !busy && !hasDraftChanges }

    func openDex() {
        guard canOpenSaveEditor else { return }
        perform { self.dex = try await self.bridge.request(BridgeRequest(command: "dex"), as: DexOverview.self); self.showingDex = true }
    }
    func updateDex(species: Int, seen: Bool, caught: Bool) {
        guard canOpenSaveEditor else { return }
        perform {
            let request = BridgeRequest(command: "updateDex", box: self.selectedBox, slot: self.selectedSlot, speciesId: species, seen: seen, caught: caught)
            let result = try await self.bridge.request(request, as: DexResult.self)
            self.installHistoryResult(result.state); self.dex = result.dex; self.status = "图鉴状态已应用到内存 · 可撤销，尚未保存"
        }
    }

    func openInventory() {
        guard canOpenSaveEditor else { return }
        perform {
            self.inventory = try await self.bridge.request(BridgeRequest(command: "inventory"), as: InventoryOverview.self)
            self.showingInventory = true
        }
    }

    func updateInventory(pouch: Int, row: Int, item: Int, count: Int, confirmed: Bool) {
        guard canOpenSaveEditor else { return }
        perform {
            let request = BridgeRequest(command: "updateInventory", box: self.selectedBox, slot: self.selectedSlot,
                itemId: item, confirmed: confirmed, pouchId: pouch, inventorySlot: row, count: count)
            let result = try await self.bridge.request(request, as: InventoryResult.self)
            self.installHistoryResult(result.state)
            self.inventory = result.inventory
            self.status = "背包修改已应用到内存 · 可撤销，尚未保存"
        }
    }

    func updateTrainer(_ value: TrainerDraft, confirmedName: Bool, onSuccess: @escaping () -> Void = {}) {
        guard canEditTrainer, let profile = overview?.profile, value.validationError(for: profile) == nil else { return }
        perform {
            let request = BridgeRequest(command: "updateTrainer", box: self.selectedBox, slot: self.selectedSlot,
                name: value.name, money: value.money, confirmTrainerName: confirmedName)
            let result = try await self.bridge.request(request, as: HistoryResult.self)
            self.installHistoryResult(result)
            self.status = "训练家资料已应用到内存 · 可撤销，尚未保存存档"
            onSuccess()
        }
    }
    var canSelectBatch: Bool { !busy && !hasDraftChanges && selectedBox >= 0 }
    var canBatchEdit: Bool { canSelectBatch && !selectedBatchSlots.isEmpty }

    func toggleBatchSlot(_ pokemon: PokemonSummary) {
        guard canSelectBatch, pokemon.occupied, pokemon.dataValid, !pokemon.locked else { return }
        if selectedBatchSlots.contains(pokemon.slot) { selectedBatchSlots.remove(pokemon.slot) }
        else { selectedBatchSlots.insert(pokemon.slot) }
    }

    func selectVisibleBatchSlots() {
        guard canSelectBatch else { return }
        selectedBatchSlots = Set(visibleSlots.filter { $0.occupied && $0.dataValid && !$0.locked }.map(\.slot))
    }

    func applyBatch(_ value: BatchDraft, confirmed: Bool, onSuccess: @escaping () -> Void = {}) {
        guard canBatchEdit, confirmed, value.validationError(generation: overview?.generation ?? 0) == nil else { return }
        let slots = selectedBatchSlots.sorted()
        perform {
            let request = BridgeRequest(command: "batchUpdate", box: self.selectedBox, slot: self.selectedSlot,
                level: value.editLevel ? value.level : nil, friendship: value.editFriendship ? value.friendship : nil,
                ivs: value.editIVs ? value.ivs : nil, evs: value.editEVs ? value.evs : nil, slots: slots, confirmed: confirmed)
            let result = try await self.bridge.request(request, as: BatchResult.self)
            self.installHistoryResult(result.state)
            self.status = "批量更新 \(result.changed) 只 · \(result.issues) 只需检查合法性 · 可一次撤销"
            onSuccess()
        }
    }

    var hasDraftChanges: Bool {
        guard let detail, let draft else { return false }
        return draft != EditDraft(detail)
    }
    var hasUnsavedChanges: Bool { hasDraftChanges || hasAppliedChanges }
    var hasAppliedChanges: Bool { history.hasChanges }
    var canUndo: Bool { !busy && !hasDraftChanges && history.canUndo }
    var canRedo: Bool { !busy && !hasDraftChanges && history.canRedo }
    var canRenameBox: Bool { !busy && !hasDraftChanges && selectedBox >= 0 && overview?.canRenameBoxes == true }
    var canRearrange: Bool {
        !busy && !hasDraftChanges && (selectedBox >= 0 || overview?.canTransferParty == true) && detail?.pokemon.occupied == true &&
            detail?.pokemon.dataValid == true && detail?.pokemon.locked == false
    }
    var canImportEntity: Bool {
        !busy && !hasDraftChanges && selectedSlot != nil && overview?.canUseEntityFiles == true &&
            detail?.pokemon.importProtected == false
    }
    var canExportEntity: Bool {
        !busy && !hasDraftChanges && overview?.canUseEntityFiles == true && overview?.isDemo == false &&
            detail?.pokemon.occupied == true && detail?.pokemon.dataValid == true
    }
    var canExport: Bool { overview != nil && overview?.isDemo == false && !busy && !hasDraftChanges }
    var canApply: Bool {
        guard let detail, let draft else { return false }
        return !busy && hasDraftChanges && detail.pokemon.occupied && detail.pokemon.dataValid &&
            !detail.pokemon.locked && draft.validationError(for: detail) == nil
    }
    var visibleSlots: [PokemonSummary] {
        let slots = contents?.slots ?? []
        guard !search.isEmpty else { return slots }
        return slots.filter { $0.occupied && ($0.speciesName.localizedCaseInsensitiveContains(search) ||
            $0.nickname.localizedCaseInsensitiveContains(search) || String($0.species).contains(search)) }
    }
    var boxName: String {
        if selectedBox == -1 { return "我的队伍" }
        return overview?.boxes.first(where: { $0.id == selectedBox })?.name ?? "盒子"
    }

    func openPanel() {
        guard !busy else { return }
        let panel = NSOpenPanel()
        panel.title = "打开宝可梦存档"
        panel.message = "选择已解密的游戏存档（如 main、.sav、.dsv）；原文件不会被修改。"
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url { open(url) }
    }

    func open(_ url: URL) {
        guard !busy, confirmDiscard(all: true) else { return }
        perform {
            let overview = try await self.bridge.request(BridgeRequest(command: "open", path: url.path), as: SaveOverview.self)
            self.install(overview)
            try await self.fetchBox()
            self.status = "已打开 \(overview.fileName) · 原文件只读"
        }
    }

    func loadDemo() {
        guard !busy, confirmDiscard(all: true) else { return }
        perform {
            let overview = try await self.bridge.request(BridgeRequest(command: "demo"), as: SaveOverview.self)
            self.install(overview)
            try await self.fetchBox()
            self.status = "演示模式 · 示例宝可梦不保证合法，不能导出"
        }
    }

    private func install(_ value: SaveOverview) {
        selectedBatchSlots.removeAll()
        overview = value
        selectedBox = value.boxes.isEmpty ? -1 : value.currentBox
        contents = nil
        detail = nil
        draft = nil
        selectedSlot = nil
        history = value.history
        search = ""
    }

    func selectBox(_ box: Int) {
        guard !busy, box != selectedBox, confirmDiscard(all: false) else { return }
        perform {
            let contents = try await self.bridge.request(BridgeRequest(command: "box", box: box), as: BoxContents.self)
            self.selectedBox = box
            self.selectedBatchSlots.removeAll()
            self.contents = contents
            self.detail = nil
            self.draft = nil
            self.selectedSlot = nil
            self.search = ""
            try await self.selectFirstOccupied()
        }
    }

    func selectSlot(_ slot: Int) {
        guard !busy, slot != selectedSlot, confirmDiscard(all: false) else { return }
        perform { try await self.fetchDetail(slot) }
    }

    private func fetchBox() async throws {
        contents = try await bridge.request(BridgeRequest(command: "box", box: selectedBox), as: BoxContents.self)
        try await selectFirstOccupied()
    }

    private func selectFirstOccupied() async throws {
        if let first = contents?.slots.first(where: \.occupied) { try await fetchDetail(first.slot) }
    }

    private func fetchDetail(_ slot: Int) async throws {
        let value = try await bridge.request(BridgeRequest(command: "detail", box: selectedBox, slot: slot), as: PokemonDetail.self)
        detail = value
        selectedSlot = slot
        draft = EditDraft(value)
        history = value.history
    }

    func apply() {
        guard canApply, let detail, let draft else { return }
        perform {
            let request = BridgeRequest(command: "update", box: detail.box, slot: detail.pokemon.slot,
                nickname: draft.nickname, level: draft.level, friendship: draft.friendship, ivs: draft.ivs,
                evs: draft.evs, natureId: draft.natureId, itemId: draft.itemId, moveIds: draft.moveIds,
                formId: draft.formId, abilitySlot: draft.abilitySlot, ballId: draft.ballId)
            let updated = try await self.bridge.request(request, as: PokemonDetail.self)
            self.detail = updated
            self.draft = EditDraft(updated)
            if let index = self.contents?.slots.firstIndex(where: { $0.slot == updated.pokemon.slot }) {
                self.contents?.slots[index] = updated.pokemon
            }
            self.history = updated.history
            self.selectedBatchSlots.removeAll()
            self.status = "修改已应用到内存 · 尚未写入文件"
        }
    }

    func resetDraft() {
        if let detail { draft = EditDraft(detail) }
    }

    func undo() { changeHistory(backwards: true) }
    func redo() { changeHistory(backwards: false) }

    private func changeHistory(backwards: Bool) {
        guard backwards ? canUndo : canRedo else { return }
        perform {
            let request = BridgeRequest(command: backwards ? "undo" : "redo", box: self.selectedBox, slot: self.selectedSlot)
            let result = try await self.bridge.request(request, as: HistoryResult.self)
            self.installHistoryResult(result)
            self.status = backwards ? "已撤销上次应用 · 原存档未改动" : "已重做修改 · 原存档未改动"
        }
    }

    private func installHistoryResult(_ result: HistoryResult) {
        selectedBatchSlots.removeAll()
        selectedBox = result.contents.box
        selectedSlot = result.detail?.pokemon.slot
        contents = result.contents
        detail = result.detail
        draft = result.detail.map(EditDraft.init)
        history = result.history
        overview?.boxes = result.boxes
        overview?.profile = result.profile
        overview?.partyCount = result.partyCount
        overview?.trainer = result.profile.name
    }

    func previewBox(_ box: Int) async throws -> BoxContents {
        try await bridge.request(BridgeRequest(command: "box", box: box), as: BoxContents.self)
    }

    func rearrange(toBox: Int, slot: Int, confirmed: Bool, onSuccess: @escaping () -> Void = {}) {
        guard canRearrange, let sourceSlot = selectedSlot else { return }
        let sourceBox = selectedBox
        perform {
            let request = BridgeRequest(command: "swapBoxSlots", box: sourceBox, slot: sourceSlot,
                targetBox: toBox, targetSlot: slot, confirmSwap: confirmed)
            let result = try await self.bridge.request(request, as: HistoryResult.self)
            self.installHistoryResult(result)
            self.search = ""
            self.status = "盒子整理已应用到内存 · 可撤销，原存档未改动"
            onSuccess()
        }
    }

    func importEntityPanel() {
        guard canImportEntity, let detail else { return }
        let panel = NSOpenPanel()
        panel.title = "导入单只宝可梦"
        panel.message = "当前存档只接受 .\(overview?.entityExtension ?? "pk") 文件，不做跨世代自动转换。"
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if detail.pokemon.occupied {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "替换这个位置的宝可梦？"
            alert.informativeText = "\(boxName) · 位置 \(detail.pokemon.slot + 1)：\(detail.pokemon.speciesName)\n导入会替换内存中的这个位置，可以撤销；原存档不会被修改。"
            alert.addButton(withTitle: "取消")
            alert.addButton(withTitle: "确认替换")
            guard alert.runModal() == .alertSecondButtonReturn else { return }
        }
        importEntity(from: url, replacing: detail.pokemon.occupied)
    }

    func importEntity(from url: URL, replacing: Bool) {
        guard canImportEntity, let slot = selectedSlot else { return }
        perform {
            let request = BridgeRequest(command: "importEntity", path: url.path, box: self.selectedBox, slot: slot, replace: replacing)
            let result = try await self.bridge.request(request, as: HistoryResult.self)
            self.installHistoryResult(result)
            self.status = "宝可梦已导入到内存 · 可撤销，尚未保存存档"
        }
    }

    func exportEntityPanel() {
        guard canExportEntity, let detail else { return }
        let panel = NSSavePanel()
        panel.title = "导出单只宝可梦"
        panel.message = "导出不等于保存整个存档，请使用一个新文件名。"
        panel.nameFieldStringValue = "Pokemon-\(detail.pokemon.species).\(overview?.entityExtension ?? "pk")"
        if panel.runModal() == .OK, let url = panel.url { exportEntity(to: url) }
    }

    func exportEntity(to url: URL) {
        guard canExportEntity, let slot = selectedSlot else { return }
        perform {
            let request = BridgeRequest(command: "exportEntity", path: url.path, box: self.selectedBox, slot: slot)
            let result = try await self.bridge.request(request, as: ExportResult.self)
            self.status = "已导出 \(URL(fileURLWithPath: result.path).lastPathComponent) · 未保存整个存档"
        }
    }

    func renameBox(_ name: String, onSuccess: @escaping () -> Void = {}) {
        guard canRenameBox else { return }
        perform {
            let request = BridgeRequest(command: "renameBox", box: self.selectedBox, slot: self.selectedSlot, name: name)
            let result = try await self.bridge.request(request, as: HistoryResult.self)
            self.installHistoryResult(result)
            self.status = "盒子名称已修改到内存 · 尚未保存存档"
            onSuccess()
        }
    }

    func discardChangesForClose() -> Bool {
        do { try safety?.discardOwnRecovery() }
        catch {
            let alert = NSAlert()
            alert.messageText = "恢复文件未能清理，窗口未关闭"
            alert.informativeText = error.localizedDescription
            alert.runModal()
            return false
        }
        resetDraft()
        history = .empty
        return true
    }

    func checkRecoveryOnLaunch() {
        guard safety != nil, !checkedRecovery else { return }
        checkedRecovery = true
        Task {
            do {
                let records = try await bridge.request(BridgeRequest(command: "listRecovery"), as: [RecoveryInfo].self)
                if overview == nil { recoveryRecords = records; showingRecovery = !records.isEmpty }
            } catch { if overview == nil { self.error = error.localizedDescription } }
        }
    }

    func showRecoveryRecords() {
        guard canUseSafety else { return }
        perform {
            self.recoveryRecords = try await self.bridge.request(BridgeRequest(command: "listRecovery"), as: [RecoveryInfo].self)
            self.showingRecovery = true
        }
    }

    func restoreRecovery(_ id: String, onSuccess: @escaping () -> Void = {}) {
        guard canUseSafety, confirmDiscard(all: true) else { return }
        perform {
            let value = try await self.bridge.request(BridgeRequest(command: "restoreRecovery", recoveryId: id), as: SaveOverview.self)
            self.install(value)
            try await self.fetchBox()
            self.status = "已恢复已应用修改 · 请另存为新文件；旧撤销历史不恢复"
            onSuccess()
        }
    }

    func deleteRecovery(_ id: String) {
        guard canUseSafety else { return }
        perform {
            self.recoveryRecords = try await self.bridge.request(BridgeRequest(command: "deleteRecovery", recoveryId: id), as: [RecoveryInfo].self)
        }
    }

    func showSafetyFolder() {
        guard let safety else { return }
        NSWorkspace.shared.activateFileViewerSelecting([safety.directory])
    }

    func exportPanel() {
        guard canExport else { return }
        let panel = NSSavePanel()
        panel.title = "另存为新存档"
        panel.message = "请使用一个新文件名；不会覆盖任何已有文件。"
        let name = overview?.fileName ?? "main"
        let url = URL(fileURLWithPath: name)
        let stem = url.deletingPathExtension().lastPathComponent
        panel.nameFieldStringValue = stem + "-edited" + (url.pathExtension.isEmpty ? "" : "." + url.pathExtension)
        if panel.runModal() == .OK, let url = panel.url {
            perform {
                let result = try await self.bridge.request(BridgeRequest(command: "export", path: url.path), as: ExportResult.self)
                self.history = result.history
                self.status = "已另存为 \(URL(fileURLWithPath: result.path).lastPathComponent) · 原文件未改动"
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: result.path)])
            }
        }
    }

    func confirmDiscard(all: Bool) -> Bool {
        guard all ? hasUnsavedChanges : hasDraftChanges else { return true }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = all ? "放弃尚未导出的修改？" : "放弃尚未应用的编辑？"
        alert.informativeText = all ? "原存档未被修改。继续后，当前未保存的修改将丢失。" : "当前表单的修改将丢失；已经应用到内存的修改会保留。"
        alert.addButton(withTitle: "取消")
        alert.addButton(withTitle: "放弃修改")
        return alert.runModal() == .alertSecondButtonReturn
    }

    private func perform(_ operation: @escaping @MainActor () async throws -> Void) {
        error = nil
        busy = true
        Task {
            defer { self.busy = false }
            do { try await operation() }
            catch { self.error = error.localizedDescription }
        }
    }
}
