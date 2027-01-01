import SwiftUI

struct StatsView: View {
    let library: Library
    let settings: Settings

    var body: some View {
        let used = library.search.items.compactMap { item in library.uses[item.id].map { (item: item, count: $0) } }.sorted { $0.count > $1.count }
        Group {
            if used.isEmpty {
                VStack(spacing: 6) {
                    Text("Nothing here yet").font(.system(size: 15, weight: .semibold))
                    Text("Your most used emoji will show up as you type them.").foregroundStyle(.secondary)
                }
                .frame(height: 220)
            } else {
                VStack(alignment: .leading, spacing: 28) {
                    summary(used)
                    ranking(used)
                    categories(used)
                }
            }
        }
        .font(.system(size: 13))
        .padding(28)
        .frame(width: 440)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func summary(_ used: [(item: Item, count: Int)]) -> some View {
        let emoji = library.search.items.filter { $0.kind == .emoji }.count
        let share = Double(used.filter { $0.item.kind == .emoji }.count) / Double(max(emoji, 1))
        return VStack(alignment: .leading, spacing: 4) {
            Text("\(used.map(\.count).reduce(0, +).formatted()) typed").font(.system(size: 28, weight: .semibold))
            Text("\(used.count.formatted()) different ones, \(share.formatted(.percent.precision(.fractionLength(0)))) of all emoji").foregroundStyle(.secondary)
        }
    }

    private func ranking(_ used: [(item: Item, count: Int)]) -> some View {
        VStack(spacing: 10) {
            ForEach(used.prefix(8), id: \.item.id) { entry in
                HStack(spacing: 12) {
                    ItemGlyph(item: entry.item, tone: settings.current.skinTone, size: 20)
                        .frame(width: 32)
                    GeometryReader { space in
                        Capsule()
                            .fill(entry.item == used[0].item ? Color.flare : .primary.opacity(0.18))
                            .frame(width: max(4, space.size.width * Double(entry.count) / Double(used[0].count)), height: 4)
                            .frame(maxHeight: .infinity)
                    }
                    Text(entry.count.formatted()).monospacedDigit().foregroundStyle(.secondary).frame(width: 52, alignment: .trailing)
                }
                .frame(height: 26)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(entry.item.name), \(entry.count)")
            }
        }
    }

    private func categories(_ used: [(item: Item, count: Int)]) -> some View {
        let total = used.map(\.count).reduce(0, +)
        let counts = Dictionary(grouping: used, by: \.item.category).mapValues { $0.map(\.count).reduce(0, +) }.sorted { $0.value > $1.value }
        return Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
            ForEach(counts.prefix(4), id: \.key) { category, count in
                GridRow {
                    Text(category)
                    Text((Double(count) / Double(total)).formatted(.percent.precision(.fractionLength(0))))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
        }
    }
}
