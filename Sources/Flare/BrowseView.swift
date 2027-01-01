import SwiftUI
import UniformTypeIdentifiers

struct BrowseView: View {
    let library: Library
    let settings: Settings
    @State var query: String
    @State private var category: String?
    @State private var selection: Item.ID?
    @State private var isAddingText = false
    @State private var isAddingImages = false
    @State private var copied: Item.ID?

    private static let mostUsed = "Most Used"

    private var tone: Int { settings.current.skinTone }

    var body: some View {
        NavigationSplitView {
            List(categories, id: \.self, selection: $category) { Text($0) }
                .navigationSplitViewColumnWidth(170)
        } content: {
            grid.navigationSplitViewColumnWidth(min: 300, ideal: 420)
        } detail: {
            detail.navigationSplitViewColumnWidth(240)
        }
        .searchable(text: $query, placement: .toolbar)
        .toolbar {
            ToolbarItem {
                Menu("Add", systemImage: "plus") {
                    Button("Text…") { isAddingText = true }
                    Button("Images…") { isAddingImages = true }
                }
            }
        }
        .frame(minWidth: 780, minHeight: 480)
        .onAppear { searched() }
        .onChange(of: category) { if category != nil { query = "" } }
        .sheet(isPresented: $isAddingText) { AddTextView(library: library) { show($0) } }
        .fileImporter(isPresented: $isAddingImages, allowedContentTypes: [.image], allowsMultipleSelection: true) { result in
            report {
                try library.add(images: result.get())
                category = Library.own
            }
        }
    }

    private var categories: [String] {
        var seen: Set<String> = []
        let all = library.search.items.map(\.category).filter { seen.insert($0).inserted }
        return library.uses.isEmpty ? all : [Self.mostUsed] + all
    }

    private var items: [Item] {
        if !query.isEmpty { return library.search.matches(query, limit: 300).map(\.item) }
        if category == Self.mostUsed {
            return library.search.items.filter { library.uses[$0.id] != nil }.sorted { library.uses[$0.id]! > library.uses[$1.id]! }
        }
        return library.search.items.filter { $0.category == category }
    }

    // MARK: grid

    private static let spacing: CGFloat = 4
    private static let inset: CGFloat = 12

    private var grid: some View {
        GeometryReader { space in
            let width: CGFloat = query.isEmpty && ["Emoticons", Library.own].contains(category) ? 110 : 44
            let columns = max(1, Int((space.size.width - Self.inset * 2 + Self.spacing) / (width + Self.spacing)))
            ScrollViewReader { scroll in
                cells(items, columns: columns)
                    .focusable()
                    .focusEffectDisabled()
                    .onMoveCommand { move($0, columns: columns, scroll) }
                    .onKeyPress(.return) {
                        guard let item = items.first(where: { $0.id == selection }) else { return .ignored }
                        copy(item)
                        return .handled
                    }
            }
        }
        .onChange(of: query) { searched() }
    }

    private func searched() {
        if query.isEmpty { category = category ?? categories.first } else { (category, selection) = (nil, items.first?.id) }
    }

    private func move(_ direction: MoveCommandDirection, columns: Int, _ scroll: ScrollViewProxy) {
        let items = items
        let step = switch direction { case .up: -columns; case .down: columns; case .left: -1; default: 1 }
        let next = items.firstIndex { $0.id == selection }.map { $0 + step } ?? 0
        guard items.indices.contains(next) else { return }
        selection = items[next].id
        scroll.scrollTo(selection)
    }

    private func cells(_ items: [Item], columns: Int) -> some View {
        ScrollView {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Self.spacing), count: columns), spacing: Self.spacing) {
                ForEach(items) { item in
                    ItemGlyph(item: item, tone: tone, size: 24)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(selection == item.id ? Color.flare.opacity(0.24) : .clear, in: .rect(cornerRadius: 8))
                        .contentShape(.rect)
                        .onTapGesture(count: 2) { copy(item) }
                        .simultaneousGesture(TapGesture().onEnded { selection = item.id })
                        .accessibilityElement()
                        .accessibilityLabel(item.name.isEmpty ? item.shortcodes.first ?? item.content : item.name)
                        .accessibilityAddTraits(selection == item.id ? [.isButton, .isSelected] : .isButton)
                        .accessibilityAction { selection = item.id }
                }
            }
            .padding(Self.inset)
        }
        .overlay { if items.isEmpty { ContentUnavailableView.search(text: query) } }
    }

    private func show(_ id: Item.ID) {
        query = ""
        category = library.search.items.first { $0.id == id }?.category
        selection = id
    }

    private func copy(_ item: Item) {
        guard let contents = item.clipboardContents(as: item.text(tone: tone)) else { return }
        Clipboard.copy(contents)
        copied = item.id
    }

    // MARK: detail

    @ViewBuilder private var detail: some View {
        if let item = library.search.items.first(where: { $0.id == selection }) {
            ItemDetail(library: library, item: item, tone: tone, isCopied: copied == item.id, copy: { copy(item) }, onChange: show)
                .id(item.id)
        } else {
            Text("Select an emoji").foregroundStyle(.secondary)
        }
    }
}

private struct ItemDetail: View {
    let library: Library
    let item: Item
    let tone: Int
    let isCopied: Bool
    let copy: () -> Void
    let onChange: (Item.ID) -> Void
    @State private var shortcut = ""
    @State private var text = ""
    @State private var isRemoving = false

    private var isOwn: Bool { item.category == Library.own }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if item.kind == .text, isOwn {
                    TextField("Text", text: $text, axis: .vertical).lineLimit(3...10).onAppear { text = item.content }
                    if text != item.content {
                        Button("Save") {
                            save()
                            onChange(text)
                        }
                        .disabled(text.isEmpty || library.search.items.contains { $0.id == text })
                    }
                } else {
                    ItemGlyph(item: item, tone: tone, size: 64).padding(.leading, -8)
                    Text(item.name.prefix(1).uppercased() + item.name.dropFirst()).font(.system(size: 15, weight: .semibold))
                }
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(item.shortcodes, id: \.self) { code in
                        HStack {
                            Text(code).textSelection(.enabled)
                            Spacer()
                            if library.shortcuts[item.id]?.contains(code) == true {
                                Button("Remove", systemImage: "minus.circle") { report { try library.removeShortcut(code, from: item.id) } }
                                    .labelStyle(.iconOnly)
                                    .buttonStyle(.borderless)
                            }
                        }
                    }
                    TextField("Shortcut", text: $shortcut, prompt: Text("Add shortcut")).onSubmit {
                        report { try library.addShortcut(shortcut, to: item.id) }
                        shortcut = ""
                    }
                }
                if let count = library.uses[item.id] {
                    Text(count == 1 ? "Used once" : "Used \(count.formatted()) times").foregroundStyle(.secondary)
                }
                HStack {
                    Button(isCopied ? "Copied" : "Copy", action: copy).keyboardShortcut("c", modifiers: [.command, .shift])
                    if isOwn { Button("Delete…", role: .destructive) { isRemoving = true } }
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        // a search from the popup replaces what is open
        .onDisappear { if isOwn, item.kind == .text { save() } }
        .confirmationDialog("Delete this item?", isPresented: $isRemoving) {
            Button("Delete", role: .destructive) { report { try library.remove(item) } }
        }
    }

    /// Changes nothing when the text is empty or already an item
    private func save() { report { try library.change(item, to: text) } }
}

/// Text of any length, with the variables that can go in it
private struct AddTextView: View {
    let library: Library
    let onAdd: (Item.ID) -> Void
    @State private var text = ""
    @State private var shortcut = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            TextField("Text", text: $text, prompt: Text("Emoji or text"), axis: .vertical).lineLimit(4...10)
            TextField("Shortcut", text: $shortcut, prompt: Text("Shortcut"))
            HStack {
                Menu("Insert Date or Time") {
                    ForEach(Snippet.variables, id: \.self) { name in
                        Button(Snippet.expand("{{ \(name) }}")) { text += "{{ \(name) }}" }
                    }
                }
                .fixedSize()
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Add") {
                    report { try library.add(text: text, shortcut: shortcut) }
                    onAdd(text)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(text.isEmpty || Library.shortcode(from: shortcut).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 400)
    }
}
