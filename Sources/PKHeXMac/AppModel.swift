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
    @Published var search = ""
    @Published var busy = false
    @Published var history: HistoryState = .empty
    @Published var status = "就绪 · 所有处理均在本机完成"
    @Published var error: String?
    private let bridge: CoreBridge

    init(bridge: CoreBridge = CoreBridge()) { self.bridge = bridge }

    var hasDraftChanges: Bool {
        guard let detail, let draft else { return false }
        return draft != EditDraft(detail)
    }
    var hasUnsavedChanges: Bool { hasDraftChanges || hasAppliedChanges }
    var hasAppliedChanges: Bool { history.hasChanges }
    var canUndo: Bool { !busy && !hasDraftChanges && history.canUndo }
    var canRedo: Bool { !busy && !hasDraftChanges && history.canRedo }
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
                evs: draft.evs, natureId: draft.natureId, itemId: draft.itemId, moveIds: draft.moveIds)
            let updated = try await self.bridge.request(request, as: PokemonDetail.self)
            self.detail = updated
            self.draft = EditDraft(updated)
            if let index = self.contents?.slots.firstIndex(where: { $0.slot == updated.pokemon.slot }) {
                self.contents?.slots[index] = updated.pokemon
            }
            self.history = updated.history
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
            self.contents = result.contents
            self.detail = result.detail
            self.draft = result.detail.map(EditDraft.init)
            self.history = result.history
            self.status = backwards ? "已撤销上次应用 · 原存档未改动" : "已重做修改 · 原存档未改动"
        }
    }

    func discardChangesForClose() {
        resetDraft()
        history = .empty
    }

    func exportPanel() {
        guard canExport else { return }
        let panel = NSSavePanel()
        panel.title = "另存为新存档"
        panel.message = "请使用一个新文件名；第一版不会覆盖任何已有文件。"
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
        busy = true
        Task {
            defer { self.busy = false }
            do { try await operation() }
            catch { self.error = error.localizedDescription }
        }
    }
}
