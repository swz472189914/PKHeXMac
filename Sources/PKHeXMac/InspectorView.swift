import SwiftUI

struct InspectorView: View {
    @ObservedObject var model: AppModel
    private let statNames = ["HP", "攻击", "防御", "特攻", "特防", "速度"]

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("宝可梦详情").font(.system(size: 12, weight: .semibold))
                Spacer()
                if let detail = model.detail {
                    Text(String(format: "#%04d", detail.pokemon.species))
                        .font(.system(size: 10, design: .monospaced)).foregroundStyle(.secondary)
                }
            }.padding(.horizontal, 20).frame(height: 48)
            Divider()
            if let detail = model.detail, detail.pokemon.occupied {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        hero(detail)
                        Divider()
                        editFields(detail)
                        Divider()
                        stats(detail)
                        Divider()
                        sectionTitle("招式", subtitle: "只读")
                        VStack(spacing: 6) {
                            ForEach(Array(detail.moves.enumerated()), id: \.offset) { index, move in
                                HStack {
                                    Text("\(index + 1)").font(.system(size: 10, design: .monospaced)).foregroundStyle(.tertiary)
                                    Text(move).font(.system(size: 11))
                                    Spacer()
                                }.padding(9).background(Theme.sidebar, in: RoundedRectangle(cornerRadius: 6))
                            }
                        }
                        Divider()
                        legality(detail)
                    }.padding(20)
                }
                Divider()
                HStack {
                    Button("还原", action: model.resetDraft).disabled(!model.hasDraftChanges || model.busy)
                    Spacer()
                    Button("应用修改", action: model.apply).buttonStyle(.borderedProminent).disabled(!model.canApply)
                }.padding(14)
            } else {
                Spacer()
                ContentUnavailableView(model.detail == nil ? "选择一只宝可梦" : "这是一个空位", systemImage: "cursorarrow.click",
                    description: Text("第一版支持编辑已有宝可梦。"))
                Spacer()
            }
        }.background(Theme.canvas)
    }

    private func hero(_ detail: PokemonDetail) -> some View {
        VStack(spacing: 9) {
            ZStack {
                Circle().fill(Theme.typeColor(detail.pokemon.type1).opacity(0.08)).frame(width: 118, height: 118)
                PokemonArtwork(pokemon: detail.pokemon, size: 110)
            }
            Text(detail.pokemon.speciesName).font(.system(size: 23, weight: .semibold, design: .rounded))
            Text("\(detail.pokemon.nickname)  ·  Lv. \(detail.pokemon.level)")
                .font(.system(size: 11)).foregroundStyle(.secondary)
            HStack(spacing: 5) {
                TypeBadge(type: detail.pokemon.type1)
                if detail.pokemon.type2 != detail.pokemon.type1 { TypeBadge(type: detail.pokemon.type2) }
                if detail.pokemon.isShiny { Image(systemName: "sparkles").foregroundStyle(.orange) }
            }
            HStack {
                Label(detail.trainer, systemImage: "person")
                Spacer()
                Text("ID \(String(detail.trainerId))").font(.system(size: 10, design: .monospaced))
            }.font(.system(size: 10)).foregroundStyle(.secondary).padding(.top, 8)
        }.frame(maxWidth: .infinity)
    }

    private func editFields(_ detail: PokemonDetail) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("基础信息", subtitle: "可编辑")
            LabeledContent("昵称") {
                TextField("昵称", text: draftBinding(\.nickname, fallback: detail.pokemon.nickname))
                    .textFieldStyle(.roundedBorder).frame(width: 165)
            }
            LabeledContent("等级") {
                Stepper(value: draftBinding(\.level, fallback: detail.pokemon.level), in: 1...100) {
                    Text("\(model.draft?.level ?? detail.pokemon.level)").monospacedDigit().frame(width: 32, alignment: .trailing)
                }.frame(width: 110)
            }
            LabeledContent("亲密度") {
                Stepper(value: draftBinding(\.friendship, fallback: detail.friendship), in: 0...255) {
                    Text("\(model.draft?.friendship ?? detail.friendship)").monospacedDigit().frame(width: 32, alignment: .trailing)
                }.frame(width: 110)
            }
            readOnlyRow("性格", value: detail.nature)
            readOnlyRow("特性", value: detail.ability)
            readOnlyRow("携带道具", value: detail.item)
            if detail.pokemon.locked || !detail.pokemon.dataValid {
                Label(detail.pokemon.locked ? "游戏锁定的位置，不能编辑。" : "数据校验失败，不能编辑。", systemImage: "lock")
                    .font(.system(size: 10)).foregroundStyle(.orange)
            }
            if let draft = model.draft, let message = draft.validationError(for: detail) {
                Text(message).font(.system(size: 10)).foregroundStyle(.red)
            }
            if model.hasDraftChanges {
                Text("应用后只修改内存，再用“另存为”写出文件。")
                    .font(.system(size: 10)).foregroundStyle(.secondary)
            }
        }.font(.system(size: 11))
            .disabled(model.busy || detail.pokemon.locked || !detail.pokemon.dataValid)
    }

    private func stats(_ detail: PokemonDetail) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("能力数据", subtitle: detail.canEditIVs ? "个体值可编辑" : "只读")
            HStack {
                Text("能力").frame(width: 38, alignment: .leading)
                Spacer()
                Text("个体值").frame(width: 90)
                Text("努力值").frame(width: 48, alignment: .trailing)
            }.font(.system(size: 9)).foregroundStyle(.tertiary)
            ForEach(0..<6, id: \.self) { index in
                HStack(spacing: 8) {
                    Text(statNames[index]).font(.system(size: 11)).frame(width: 38, alignment: .leading)
                    GeometryReader { geometry in
                        RoundedRectangle(cornerRadius: 2).fill(Theme.accent.opacity(0.1))
                            .overlay(alignment: .leading) {
                                RoundedRectangle(cornerRadius: 2).fill(Theme.accent.opacity(0.55))
                                    .frame(width: geometry.size.width * CGFloat(model.draft?.ivs[index] ?? detail.ivs[index]) / CGFloat(max(1, detail.maxIV)))
                            }
                    }.frame(height: 4)
                    Stepper(value: Binding(get: { model.draft?.ivs[index] ?? detail.ivs[index] },
                        set: { model.draft?.ivs[index] = $0 }), in: 0...detail.maxIV) {
                        Text("\(model.draft?.ivs[index] ?? detail.ivs[index])")
                            .font(.system(size: 10, design: .monospaced)).frame(width: 20, alignment: .trailing)
                    }.frame(width: 82).disabled(!detail.canEditIVs || detail.pokemon.locked || !detail.pokemon.dataValid || model.busy)
                    Text("\(detail.evs[index])").font(.system(size: 10, design: .monospaced)).foregroundStyle(.secondary)
                        .frame(width: 35, alignment: .trailing)
                }
            }
        }
    }

    private func legality(_ detail: PokemonDetail) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("合法性检查", subtitle: "PKHeX.Core")
            Label(detail.legal ? "通过检查" : detail.parsed ? "发现需要注意的问题" : "检查未完整完成",
                systemImage: detail.legal ? "checkmark.shield" : "exclamationmark.shield")
                .font(.system(size: 11, weight: .medium)).foregroundStyle(detail.legal ? Theme.accent : .orange)
            DisclosureGroup("查看详细报告") {
                Text(model.hasDraftChanges ? "当前报告对应上次应用的数据。\n\n" + detail.report : detail.report)
                    .font(.system(size: 10)).foregroundStyle(.secondary).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)
            }.font(.system(size: 11))
            Text("通过检查不代表官方认可，也不保证联网安全。")
                .font(.system(size: 9)).foregroundStyle(.tertiary)
        }
    }

    private func sectionTitle(_ title: String, subtitle: String) -> some View {
        HStack {
            Text(title).font(.system(size: 11, weight: .semibold))
            Spacer()
            Text(subtitle).font(.system(size: 9)).foregroundStyle(.tertiary)
        }
    }

    private func readOnlyRow(_ title: String, value: String) -> some View {
        HStack { Text(title).foregroundStyle(.secondary); Spacer(); Text(value).lineLimit(1) }
    }

    private func draftBinding<T>(_ keyPath: WritableKeyPath<EditDraft, T>, fallback: T) -> Binding<T> {
        Binding(get: { model.draft?[keyPath: keyPath] ?? fallback }, set: { model.draft?[keyPath: keyPath] = $0 })
    }
}
