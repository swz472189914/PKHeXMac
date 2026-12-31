import Foundation

struct SaveOverview: Decodable, Sendable {
    let fileName: String
    let game: String
    let generation: Int
    var trainer: String
    let trainerId: UInt32
    let playTime: String
    let checksumsValid: Bool
    let isDemo: Bool
    var boxes: [BoxSummary]
    var partyCount: Int
    let boxSlotCount: Int
    let currentBox: Int
    let catalog: EditorCatalog
    let history: HistoryState
    let canRenameBoxes: Bool
    let canUseEntityFiles: Bool
    let entityExtension: String
    var profile: TrainerProfile
    let canTransferParty: Bool
}

struct BoxSummary: Decodable, Identifiable, Sendable {
    let id: Int
    let name: String
    var count: Int
}

struct BoxContents: Decodable, Sendable {
    let box: Int
    var slots: [PokemonSummary]
}

struct PokemonSummary: Decodable, Identifiable, Sendable {
    var id: Int { slot }
    let slot: Int
    let species: Int
    let form: Int
    let speciesName: String
    let nickname: String
    let level: Int
    let isShiny: Bool
    let isEgg: Bool
    let dataValid: Bool
    let locked: Bool
    let type1: Int
    let type2: Int
    let importProtected: Bool
    var occupied: Bool { species != 0 }
}

struct PokemonDetail: Decodable, Sendable {
    let box: Int
    let pokemon: PokemonSummary
    let trainer: String
    let trainerId: UInt32
    let friendship: Int
    let nature: String
    let ability: String
    let item: String
    let ivs: [Int]
    let evs: [Int]
    let moves: [String]
    let maxIV: Int
    let maxNicknameLength: Int
    let canEditIVs: Bool
    let legal: Bool
    let parsed: Bool
    let report: String
    let natureId: Int
    let itemId: Int
    let moveIds: [Int]
    let maxEV: Int
    let canEditEVs: Bool
    let canEditNature: Bool
    let statNature: String
    let history: HistoryState
    let forms: [FormOption]
    let abilitySlot: Int
    let ballId: Int
    let ball: String
    let canEditAbility: Bool
    let canEditForm: Bool
    let canEditBall: Bool
}

struct EditorOption: Decodable, Identifiable, Sendable {
    let id: Int
    let name: String
}

struct FormOption: Decodable, Identifiable, Sendable {
    let id: Int
    let name: String
    let abilities: [EditorOption]
}

struct EditorCatalog: Decodable, Sendable {
    let items: [EditorOption]
    let moves: [EditorOption]
    let natures: [EditorOption]
    let balls: [EditorOption]
}

struct HistoryState: Decodable, Sendable {
    let canUndo: Bool
    let canRedo: Bool
    let hasChanges: Bool
    let safetyWarning: String?
    static let empty = HistoryState(canUndo: false, canRedo: false, hasChanges: false, safetyWarning: nil)
}

struct RecoveryInfo: Decodable, Identifiable, Sendable {
    let id: String
    let fileName: String
    let savedAt: String
}

struct HistoryResult: Decodable, Sendable {
    let history: HistoryState
    let contents: BoxContents
    let detail: PokemonDetail?
    let boxes: [BoxSummary]
    let profile: TrainerProfile
    let partyCount: Int
}

struct TrainerProfile: Decodable, Sendable {
    let name: String
    let trainerId: UInt32
    let money: UInt32
    let maxMoney: Int
    let maxNameLength: Int
    let canEdit: Bool
}

struct TrainerDraft: Equatable {
    var name: String
    var money: Int
    func validationError(for profile: TrainerProfile) -> String? {
        if !profile.canEdit { return "当前格式的训练家资料暂为只读。" }
        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || name.utf16.count > profile.maxNameLength ||
            name.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) {
            return "名称不能为空，最多 \(profile.maxNameLength) 个 UTF-16 字符，不能含控制字符。"
        }
        if !(0...profile.maxMoney).contains(money) { return "金钱范围为 0–\(profile.maxMoney)。" }
        return nil
    }
}

struct EditDraft: Equatable {
    var nickname: String
    var level: Int
    var friendship: Int
    var ivs: [Int]
    var evs: [Int]
    var natureId: Int
    var itemId: Int
    var moveIds: [Int]
    var formId: Int
    var abilitySlot: Int
    var ballId: Int

    init(_ detail: PokemonDetail) {
        nickname = detail.pokemon.nickname
        level = detail.pokemon.level
        friendship = detail.friendship
        ivs = detail.ivs
        evs = detail.evs
        natureId = detail.natureId
        itemId = detail.itemId
        moveIds = detail.moveIds
        formId = detail.pokemon.form
        abilitySlot = detail.abilitySlot
        ballId = detail.ballId
    }

    func validationError(for detail: PokemonDetail) -> String? {
        if nickname.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
            nickname.utf16.count > detail.maxNicknameLength ||
            nickname.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) {
            return "昵称不能为空，最多 \(detail.maxNicknameLength) 个 UTF-16 字符，且不能包含控制字符。"
        }
        if !(1...100).contains(level) { return "等级应为 1–100。" }
        if !(0...255).contains(friendship) { return "亲密度应为 0–255。" }
        if ivs.count != 6 || ivs.contains(where: { !(0...detail.maxIV).contains($0) }) {
            return "每项个体值应为 0–\(detail.maxIV)。"
        }
        if !detail.canEditIVs && ivs != detail.ivs { return "该世代暂不支持编辑个体值。" }
        if evs.count != 6 { return "需要 6 项努力值。" }
        if evs != detail.evs {
            if !detail.canEditEVs { return "该格式的努力值暂为只读。" }
            if evs.contains(where: { !(0...detail.maxEV).contains($0) }) { return "每项努力值应为 0–\(detail.maxEV)。" }
            if evs.reduce(0, +) > 510 { return "努力值总和不能超过 510。" }
        }
        if natureId != detail.natureId && (!detail.canEditNature || !(0...24).contains(natureId)) {
            return "前四世代性格关联 PID，暂为只读；性格编号应为 0–24。"
        }
        if itemId < 0 { return "道具编号不能为负数。" }
        if formId != detail.pokemon.form && (!detail.canEditForm || !detail.forms.contains(where: { $0.id == formId })) {
            return "该形态不适用于当前游戏或性别；前五世代形态暂为只读。"
        }
        if abilitySlot != detail.abilitySlot && !detail.canEditAbility { return "该格式的特性暂为只读。" }
        if abilitySlot != detail.abilitySlot || formId != detail.pokemon.form {
            if detail.forms.first(where: { $0.id == formId })?.abilities.contains(where: { $0.id == abilitySlot }) != true {
                return "请选择目标形态支持的特性位置。"
            }
        }
        if ballId != detail.ballId && (!detail.canEditBall || !(1...255).contains(ballId)) { return "球种不适用于当前格式。" }
        if moveIds.count != 4 { return "需要 4 个招式位置。" }
        if moveIds != detail.moveIds {
            let occupied = moveIds.filter { $0 != 0 }
            if moveIds.contains(where: { $0 < 0 }) || occupied.isEmpty || Set(occupied).count != occupied.count ||
                Array(moveIds.prefix(occupied.count)) != occupied {
                return "至少保留一个招式；招式不能重复，空位置必须在末尾。"
            }
        }
        return nil
    }
}

struct BridgeRequest: Encodable, Sendable {
    let command: String
    var path: String? = nil
    var box: Int? = nil
    var slot: Int? = nil
    var nickname: String? = nil
    var level: Int? = nil
    var friendship: Int? = nil
    var ivs: [Int]? = nil
    var evs: [Int]? = nil
    var natureId: Int? = nil
    var itemId: Int? = nil
    var moveIds: [Int]? = nil
    var name: String? = nil
    var replace: Bool? = nil
    var targetBox: Int? = nil
    var targetSlot: Int? = nil
    var confirmSwap: Bool? = nil
    var formId: Int? = nil
    var abilitySlot: Int? = nil
    var ballId: Int? = nil
    var recoveryId: String? = nil
    var slots: [Int]? = nil
    var confirmed: Bool? = nil
    var money: Int? = nil
    var confirmTrainerName: Bool? = nil
    var pouchId: Int? = nil
    var inventorySlot: Int? = nil
    var count: Int? = nil
    var speciesId: Int? = nil
    var seen: Bool? = nil
    var caught: Bool? = nil
}

struct ExportResult: Decodable, Sendable {
    let path: String
    let bytes: Int
    let history: HistoryState
}

struct BatchResult: Decodable, Sendable {
    let state: HistoryResult
    let changed: Int
    let issues: Int
}

struct BagOption: Decodable, Identifiable, Sendable { let id: Int; let name: String; let maxCount: Int }
struct BagRow: Decodable, Identifiable, Sendable { var id: Int { slot }; let slot: Int; let itemId: Int; let name: String; let count: Int }
struct BagPouch: Decodable, Identifiable, Sendable { let id: Int; let name: String; let canEdit: Bool; let rows: [BagRow]; let options: [BagOption] }
struct InventoryOverview: Decodable, Sendable { let pouches: [BagPouch] }
struct InventoryResult: Decodable, Sendable { let state: HistoryResult; let inventory: InventoryOverview }
struct DexEntry: Decodable, Identifiable, Sendable { let id: Int; let name: String; let seen: Bool; let caught: Bool }
struct DexOverview: Decodable, Sendable { let canEdit: Bool; let entries: [DexEntry] }
struct DexResult: Decodable, Sendable { let state: HistoryResult; let dex: DexOverview }

struct BatchDraft: Equatable {
    var editLevel = false
    var level = 50
    var editFriendship = false
    var friendship = 255
    var editIVs = false
    var ivs = Array(repeating: 31, count: 6)
    var editEVs = false
    var evs = Array(repeating: 0, count: 6)

    var hasFields: Bool { editLevel || editFriendship || editIVs || editEVs }
    func validationError(generation: Int) -> String? {
        if !hasFields { return "至少选择一个要覆盖的字段。" }
        if editLevel && !(1...100).contains(level) { return "等级应为 1–100。" }
        if editFriendship && (generation == 1 || !(0...255).contains(friendship)) { return "亲密度应为 0–255，第一世代没有该字段。" }
        if editIVs && (generation < 3 || ivs.count != 6 || ivs.contains(where: { !(0...31).contains($0) })) { return "个体值需为 0–31，第一、二世代暂不支持。" }
        if editEVs {
            let maximum = generation >= 6 ? 252 : 255
            if generation < 3 || evs.count != 6 || evs.contains(where: { !(0...maximum).contains($0) }) || evs.reduce(0, +) > 510 {
                return "努力值单项最多 \(maximum)，总和最多 510；第一、二世代暂不支持。"
            }
        }
        return nil
    }
}

struct BridgeResponse<T: Decodable>: Decodable {
    let ok: Bool
    let data: T?
    let error: String?
}
