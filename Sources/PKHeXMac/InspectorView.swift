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
                        moves(detail)
                        Divider()
                        legality(detail)
                    }.padding(20)
                }
                Divider()
                HStack {
                    Button(action: model.importEntityPanel) { Label("导入…", systemImage: "square.and.arrow.down") }
                        .disabled(!model.canImportEntity)
                    Button(action: model.exportEntityPanel) { Label("导出…", systemImage: "square.and.arrow.up") }
                        .disabled(!model.canExportEntity)
                    Button("移动/交换…") { model.showingRearrange = true }.disabled(!model.canRearrange)
                    Spacer()
                }.font(.system(size: 11)).padding(.horizontal, 14).padding(.top, 12)
                HStack {
                    Button("还原", action: model.resetDraft).disabled(!model.hasDraftChanges || model.busy)
                    Spacer()
                    Button("应用修改", action: model.apply).buttonStyle(.borderedProminent).disabled(!model.canApply)
                }.padding(14)
            } else {
                Spacer()
                ContentUnavailableView(model.detail == nil ? "选择一只宝可梦" : "这是一个空位", systemImage: "cursorarrow.click",
                    description: Text(model.overview?.canUseEntityFiles == true ? "选择空位可导入同格式宝可梦文件。" : "当前格式暂不支持单体导入。"))
                Button("导入宝可梦…", action: model.importEntityPanel).disabled(!model.canImportEntity)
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
                }.frame(width: 110).disabled(model.overview?.generation == 1)
            }
            LabeledContent("原始性格") {
                OptionPicker(title: "选择性格", options: model.overview?.catalog.natures ?? [],
                    selection: draftBinding(\.natureId, fallback: detail.natureId), fallbackName: detail.nature)
                    .frame(width: 165).disabled(!detail.canEditNature)
            }
            if !detail.canEditNature {
                Text("前四世代性格关联 PID，暂为只读。")
                    .font(.system(size: 9)).foregroundStyle(.tertiary)
            } else if detail.statNature != detail.nature {
                readOnlyRow("薄荷性格（保留）", value: detail.statNature)
            }
            LabeledContent("形态") {
                OptionPicker(title: "选择形态", options: detail.forms.map { EditorOption(id: $0.id, name: $0.name) },
                    selection: draftBinding(\.formId, fallback: detail.pokemon.form), fallbackName: "形态 \(detail.pokemon.form)")
                    .frame(width: 165).disabled(!detail.canEditForm)
            }
            LabeledContent("特性") {
                OptionPicker(title: "选择特性位置", options: detail.forms.first(where: { $0.id == model.draft?.formId })?.abilities ?? [],
                    selection: draftBinding(\.abilitySlot, fallback: detail.abilitySlot), fallbackName: detail.ability)
                    .frame(width: 165).disabled(!detail.canEditAbility)
            }
            LabeledContent("球种") {
                OptionPicker(title: "选择球种", options: model.overview?.catalog.balls ?? [],
                    selection: draftBinding(\.ballId, fallback: detail.ballId), fallbackName: detail.ball)
                    .frame(width: 165)
                    .disabled(!detail.canEditBall)
            }
            Text("特性与形态从第六世代起开放；战斗/合体及不符合性别的形态不提供。可用选项不等于合法获取，请检查报告。")
                .font(.system(size: 9)).foregroundStyle(.secondary)
            LabeledContent("携带道具") {
                OptionPicker(title: "选择携带道具", options: model.overview?.catalog.items ?? [],
                    selection: draftBinding(\.itemId, fallback: detail.itemId), fallbackName: detail.item)
                    .frame(width: 165)
            }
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
            .onChange(of: model.draft?.formId) { _, value in
                if let form = detail.forms.first(where: { $0.id == value }),
                   !form.abilities.contains(where: { $0.id == model.draft?.abilitySlot }) {
                    model.draft?.abilitySlot = form.abilities.first?.id ?? -1
                }
            }
            .disabled(model.busy || detail.pokemon.locked || !detail.pokemon.dataValid)
    }

    private func stats(_ detail: PokemonDetail) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("能力数据", subtitle: detail.canEditEVs ? "个体值 / 努力值" : "努力值只读")
            HStack {
                Text("能力").frame(width: 38, alignment: .leading)
                Spacer()
                Text("个体值").frame(width: 80)
                Text("努力值").frame(width: 80)
            }.font(.system(size: 9)).foregroundStyle(.tertiary)
            ForEach(0..<6, id: \.self) { index in
                HStack(spacing: 8) {
                    Text(statNames[index]).font(.system(size: 11)).frame(width: 38, alignment: .leading)
                    Spacer(minLength: 0)
                    StatValueEditor(title: "\(statNames[index])个体值", value: Binding(
                        get: { model.draft?.ivs[index] ?? detail.ivs[index] }, set: { model.draft?.ivs[index] = $0 }), maximum: detail.maxIV)
                        .disabled(!detail.canEditIVs)
                    StatValueEditor(title: "\(statNames[index])努力值", value: Binding(
                        get: { model.draft?.evs[index] ?? detail.evs[index] }, set: { model.draft?.evs[index] = $0 }), maximum: detail.maxEV)
                        .disabled(!detail.canEditEVs)
                }
            }
            if detail.canEditEVs {
                let total = (model.draft?.evs ?? detail.evs).reduce(0, +)
                HStack {
                    Text("努力值总和")
                    Spacer()
                    Text("\(total) / 510").monospacedDigit().foregroundStyle(total > 510 ? .red : .secondary)
                }.font(.system(size: 10)).foregroundStyle(.secondary)
            }
        }.disabled(model.busy || detail.pokemon.locked || !detail.pokemon.dataValid)
    }

    private func moves(_ detail: PokemonDetail) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            sectionTitle("招式", subtitle: "可搜索名称 / 编号")
            ForEach(0..<4, id: \.self) { index in
                HStack {
                    Text("\(index + 1)").font(.system(size: 10, design: .monospaced)).foregroundStyle(.tertiary)
                    OptionPicker(title: "选择第 \(index + 1) 个招式", options: model.overview?.catalog.moves ?? [],
                        selection: Binding(get: { model.draft?.moveIds[index] ?? detail.moveIds[index] },
                            set: { model.draft?.moveIds[index] = $0 }), fallbackName: detail.moves[index])
                }.padding(7).background(Theme.sidebar, in: RoundedRectangle(cornerRadius: 6))
            }
            Text("列表仅按游戏筛选，不保证该宝可梦能学会。更换招式会重置该位置的 PP 提升次数和 PP；应用后请检查报告。")
                .font(.system(size: 9)).foregroundStyle(.secondary)
        }.disabled(model.busy || detail.pokemon.locked || !detail.pokemon.dataValid)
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

struct StatValueEditor: View {
    let title: String
    @Binding var value: Int
    let maximum: Int

    var body: some View {
        HStack(spacing: 4) {
            TextField(title, value: $value, format: .number.grouping(.never))
                .textFieldStyle(.roundedBorder).font(.system(size: 10, design: .monospaced))
                .multilineTextAlignment(.trailing).frame(width: 43)
            Stepper(title, value: $value, in: 0...maximum).labelsHidden().controlSize(.mini)
        }.frame(width: 80).accessibilityElement(children: .contain).accessibilityLabel(title)
    }
}
