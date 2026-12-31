import SwiftUI

struct OptionPicker: View {
    let title: String
    let options: [EditorOption]
    @Binding var selection: Int
    let fallbackName: String
    @State private var showing = false
    @State private var query = ""

    private var selectedName: String {
        options.first(where: { $0.id == selection })?.name ?? fallbackName
    }

    private var visibleOptions: [EditorOption] {
        var values = options
        // Preserve unsupported values already in a save; don't silently replace them on unrelated edits.
        if !values.contains(where: { $0.id == selection }) {
            values.insert(EditorOption(id: selection, name: fallbackName + "（现有值）"), at: 0)
        }
        guard !query.isEmpty else { return values }
        return values.filter { $0.name.localizedCaseInsensitiveContains(query) || String($0.id).contains(query) }
    }

    var body: some View {
        Button {
            query = ""
            showing = true
        } label: {
            HStack(spacing: 5) {
                Text(selectedName).lineLimit(1)
                Spacer(minLength: 2)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 8)).foregroundStyle(.secondary)
            }.font(.system(size: 11)).contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(title + "，" + selectedName)
        .popover(isPresented: $showing) {
            VStack(alignment: .leading, spacing: 10) {
                Text(title).font(.system(size: 12, weight: .semibold))
                TextField("搜索名称或编号", text: $query).textFieldStyle(.roundedBorder)
                if visibleOptions.isEmpty {
                    ContentUnavailableView("没有匹配结果", systemImage: "magnifyingglass")
                } else {
                    ScrollViewReader { reader in
                        ScrollView {
                            LazyVStack(spacing: 2) {
                                ForEach(visibleOptions) { option in
                                    Button {
                                        selection = option.id
                                        showing = false
                                    } label: {
                                        HStack {
                                            Text(option.name).lineLimit(1)
                                            Spacer()
                                            Text("#\(option.id)").font(.system(size: 9, design: .monospaced)).foregroundStyle(.secondary)
                                            Image(systemName: "checkmark").opacity(option.id == selection ? 1 : 0)
                                        }.font(.system(size: 11)).padding(8).contentShape(Rectangle())
                                            .background(option.id == selection ? Theme.accent.opacity(0.08) : .clear,
                                                in: RoundedRectangle(cornerRadius: 5))
                                    }.buttonStyle(.plain).id(option.id)
                                }
                            }
                        }.onAppear { reader.scrollTo(selection, anchor: .center) }
                    }
                }
            }.padding(14).frame(width: 280, height: 340)
        }
    }
}
