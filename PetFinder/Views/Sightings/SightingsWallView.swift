import SwiftUI

/// 路人拍的全部走失寵物：AI 漏判時的人工容錯防線，飼主可以自己翻找線索
struct SightingsWallView: View {
    @Environment(AppStore.self) private var store
    @Environment(AppRouter.self) private var router
    @Environment(LocationManager.self) private var location
    @State private var species: Species = .cat
    @State private var showFilter = false

    var body: some View {
        @Bindable var router = router
        @Bindable var store = store
        let items = store.sightings
            .filter { $0.traits.species == species && store.filter.matches($0, ignoreSpecies: true) }
            .sorted { $0.seenAt > $1.seenAt }
        let groups = groupedByCity(items)

        NavigationStack(path: $router.sightingsPath) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Picker("類別", selection: $species) {
                        ForEach(Species.allCases) { s in
                            Label(s == .other ? "其他（鳥/兔/鼠）" : s.rawValue, systemImage: s.symbol).tag(s)
                        }
                    }
                    .pickerStyle(.segmented)

                    SearchBar(text: $store.filter.keyword, filterCount: store.filter.activeCount) { showFilter = true }

                    Text("路人隨手拍下、以及爬蟲從 FB 社團、PTT、Dcard、政府協尋網匯整的目擊回報。AI 沒配對到時，您可以自己滑滑看。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)

                    if items.isEmpty {
                        ContentUnavailableView("沒有符合的目擊回報", systemImage: "photo.on.rectangle.angled")
                            .padding(.top, 30)
                    }

                    ForEach(groups, id: \.city) { group in
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text(group.city).font(.title3.bold())
                                Text("\(group.items.count) 筆").foregroundStyle(.secondary)
                            }
                            MasonryGrid(items: group.items) { sighting in
                                NavigationLink(value: Route.sighting(sighting.id)) {
                                    SightingCard(sighting: sighting)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(.horizontal)
                .padding(.bottom, 16)
            }
            .background(Theme.background)
            .reservesBottomBarSpace()
            .navigationTitle("路人拍的全部")
            .appToolbar()
            .routeDestinations()
            .sheet(isPresented: $showFilter) { FilterView() }
        }
    }

    /// 依縣市分組，目前所在縣市排最前面
    private func groupedByCity(_ items: [Sighting]) -> [(city: String, items: [Sighting])] {
        let grouped = Dictionary(grouping: items, by: \.city)
        let home = location.currentCity ?? store.profile.city
        return grouped
            .map { (city: $0.key, items: $0.value) }
            .sorted { lhs, rhs in
                if lhs.city == home { return true }
                if rhs.city == home { return false }
                return (Taiwan.cities.firstIndex(of: lhs.city) ?? 99) < (Taiwan.cities.firstIndex(of: rhs.city) ?? 99)
            }
    }
}

/// 兩欄瀑布流
struct MasonryGrid<Content: View>: View {
    var items: [Sighting]
    @ViewBuilder var content: (Sighting) -> Content

    var body: some View {
        let columns = split(items)
        HStack(alignment: .top, spacing: 10) {
            VStack(spacing: 10) { ForEach(columns.0) { content($0) } }
            VStack(spacing: 10) { ForEach(columns.1) { content($0) } }
        }
    }

    /// 依估計高度輪流放入較矮的那一欄
    private func split(_ items: [Sighting]) -> ([Sighting], [Sighting]) {
        var left: [Sighting] = [], right: [Sighting] = []
        var leftHeight = 0.0, rightHeight = 0.0
        for item in items {
            let height = SightingCard.photoHeight(for: item) + Double(min(item.note.count, 60)) * 0.8 + 60
            if leftHeight <= rightHeight {
                left.append(item); leftHeight += height
            } else {
                right.append(item); rightHeight += height
            }
        }
        return (left, right)
    }
}

struct SightingCard: View {
    var sighting: Sighting

    static func photoHeight(for sighting: Sighting) -> Double {
        // 讓佔位圖高度有變化，呈現瀑布流效果
        [150.0, 190, 170, 210][Int(sighting.id.uuid.0) % 4]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            PetPhotoView(photoID: sighting.photoID, species: sighting.traits.species, colors: sighting.traits.colors, cornerRadius: 10)
                .frame(height: Self.photoHeight(for: sighting))
                .frame(maxWidth: .infinity)
                .clipped()
                .overlay(alignment: .topLeading) {
                    if sighting.source.isCrawler {
                        TagLabel(text: sighting.source.rawValue, color: Theme.navy, symbol: "globe", filled: true)
                            .padding(6)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if sighting.linkedLostPostID != nil {
                        Image(systemName: "checkmark.seal.fill")
                            .foregroundStyle(.white, Theme.green)
                            .font(.title3)
                            .padding(6)
                    }
                }
            Text(sighting.note)
                .font(.subheadline)
                .lineLimit(3)
                .foregroundStyle(.primary)
            HStack(spacing: 4) {
                TagLabel(text: sighting.kind.rawValue, color: sighting.kind == .injured ? Theme.lostRed : Theme.sightingYellow)
                Spacer(minLength: 0)
                Text(sighting.seenAt.relativeText).font(.caption2).foregroundStyle(.secondary)
            }
            Label(sighting.address, systemImage: "mappin")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(8)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}
