import AppKit
import SwiftUI

enum Theme {
    static let accent = Color(red: 0.21, green: 0.42, blue: 0.34)
    static let canvas = Color(nsColor: .textBackgroundColor)
    static let sidebar = Color(nsColor: .windowBackgroundColor)
    static let card = Color(nsColor: .controlBackgroundColor)
    static let typeNames = ["一般", "格斗", "飞行", "毒", "地面", "岩石", "虫", "幽灵", "钢", "火", "水", "草", "电", "超能力", "冰", "龙", "恶", "妖精"]
    static func typeColor(_ id: Int) -> Color {
        switch id {
        case 9: return .orange
        case 10, 14: return .blue
        case 6, 11: return .green
        case 12: return Color(red: 0.72, green: 0.55, blue: 0.10)
        case 3, 7, 15: return .purple
        case 13, 17: return .pink
        case 4, 5: return .brown
        default: return .gray
        }
    }
}

struct PokemonArtwork: View {
    let pokemon: PokemonSummary
    var size: CGFloat = 64

    private var image: NSImage? {
        let folder = Bundle.main.resourceURL?.appendingPathComponent("Sprites")
        let form = pokemon.form > 0 ? "-\(pokemon.form)" : ""
        guard let folder else { return nil }
        return NSImage(contentsOf: folder.appendingPathComponent("a_\(pokemon.species)\(form).png"))
            ?? NSImage(contentsOf: folder.appendingPathComponent("a_\(pokemon.species).png"))
    }

    var body: some View {
        Group {
            if pokemon.isEgg {
                Image(systemName: "oval.portrait.fill").font(.system(size: size * 0.55)).foregroundStyle(.secondary)
            } else if let image {
                Image(nsImage: image).resizable().interpolation(.high).scaledToFit()
            } else {
                Image(systemName: "circle.hexagongrid.fill")
                    .font(.system(size: size * 0.5)).foregroundStyle(Theme.typeColor(pokemon.type1))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

struct TypeBadge: View {
    let type: Int
    var body: some View {
        Text(Theme.typeNames.indices.contains(type) ? Theme.typeNames[type] : "未知")
            .font(.system(size: 10, weight: .semibold))
            .padding(.horizontal, 9).padding(.vertical, 4)
            .foregroundStyle(Theme.typeColor(type))
            .background(Theme.typeColor(type).opacity(0.10), in: Capsule())
    }
}
