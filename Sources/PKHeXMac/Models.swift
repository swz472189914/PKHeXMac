import Foundation

struct SaveOverview: Decodable, Sendable {
    let fileName: String
    let game: String
    let generation: Int
    let trainer: String
    let trainerId: UInt32
    let playTime: String
    let checksumsValid: Bool
    let isDemo: Bool
    let boxes: [BoxSummary]
    let partyCount: Int
    let boxSlotCount: Int
    let currentBox: Int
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
}

struct EditDraft: Equatable {
    var nickname: String
    var level: Int
    var friendship: Int
    var ivs: [Int]

    init(_ detail: PokemonDetail) {
        nickname = detail.pokemon.nickname
        level = detail.pokemon.level
        friendship = detail.friendship
        ivs = detail.ivs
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
}

struct ExportResult: Decodable, Sendable {
    let path: String
    let bytes: Int
}

struct BridgeResponse<T: Decodable>: Decodable {
    let ok: Bool
    let data: T?
    let error: String?
}
