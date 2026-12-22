import SwiftUI

/// 遺失區（首頁）：近 72 小時的協尋文
struct HomeView: View {
    @Environment(AppStore.self) private var store
    @Environment(AppRouter.self) private var router
    @Environment(LocationManager.self) private var location
    @State private var showAll = false
    @State private var showFilter = false
    @State private var showNewPost = false

    var body: some View {
        @Bindable var router = router
        @Bindable var store = store
        let posts = store.homePosts(showAll: showAll)

        NavigationStack(path: $router.lostPath) {
            ScrollView {
                VStack(spacing: 14) {
                    Text("孩回來嗎？讓每一隻走失的毛孩被看見、被找到")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.orange)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    SearchBar(text: $store.filter.keyword, filterCount: store.filter.activeCount) {
                        showFilter = true
                    }
                    nearbyBanner
                    HStack {
                        Text(showAll ? "全部協尋中" : "近 72 小時遺失")
                            .font(.headline)
                        Text("\(posts.count) 筆")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Toggle("顯示全部", isOn: $showAll.animation())
                            .toggleStyle(.button)
                            .controlSize(.small)
                    }
                    if posts.isEmpty {
                        ContentUnavailableView(
                            "目前沒有符合的遺失文",
                            systemImage: "pawprint",
                            description: Text(store.filter.isActive ? "試著放寬篩選條件" : "很好！附近沒有走失的毛孩")
                        )
                        .padding(.top, 40)
                    } else {
                        LazyVStack(spacing: 12) {
                            ForEach(posts) { post in
                                NavigationLink(value: Route.lostPost(post.id)) {
                                    LostPostCard(post: post, isMine: store.isMine(post))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(.horizontal)
                .padding(.bottom, 80)
            }
            .background(Theme.background)
            .overlay(alignment: .bottomTrailing) {
                FloatingButton(symbol: "plus", title: "發布協尋") { showNewPost = true }
            }
            .reservesBottomBarSpace()
            .navigationTitle("遺失區")
            .appToolbar()
            .routeDestinations()
            .sheet(isPresented: $showFilter) {
                FilterView { router.tab = .map }
            }
            .sheet(isPresented: $showNewPost) {
                NewLostPostView()
            }
        }
    }

    /// 走到哪裡，打開 App 就能看到身邊有沒有動物走失
    @ViewBuilder
    private var nearbyBanner: some View {
        let nearby = store.nearbyActivePosts(around: location.bestCoordinate, within: 2000)
        if !nearby.isEmpty {
            Button {
                router.tab = .map
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "dot.radiowaves.left.and.right")
                        .font(.title3)
                        .foregroundStyle(Theme.lostRed)
                        .symbolEffect(.pulse)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("你附近 2 公里內有 \(nearby.count) 起走失案件")
                            .font(.subheadline.bold())
                        Text(nearby.map(\.petName).joined(separator: "、") + " · 點我在地圖上查看")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                }
                .padding(12)
                .background(Theme.lostRed.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
            }
            .buttonStyle(.plain)
        }
    }
}

struct SearchBar: View {
    @Binding var text: String
    var filterCount: Int
    var onFilter: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("搜尋品種、名字、行政區…", text: $text)
                    .submitLabel(.search)
                if !text.isEmpty {
                    Button { text = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary)
                    }
                }
            }
            .padding(10)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))

            Button(action: onFilter) {
                Image(systemName: "line.3.horizontal.decrease.circle\(filterCount > 0 ? ".fill" : "")")
                    .font(.title2)
                    .overlay(alignment: .topTrailing) {
                        if filterCount > 0 {
                            Text("\(filterCount)")
                                .font(.caption2.bold())
                                .foregroundStyle(.white)
                                .padding(4)
                                .background(Circle().fill(Theme.lostRed))
                                .offset(x: 6, y: -6)
                        }
                    }
            }
            .accessibilityLabel("進階篩選")
        }
    }
}

struct LostPostCard: View {
    var post: LostPost
    var isMine = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text(post.title)
                        .font(.headline)
                        .lineLimit(1)
                    if post.isBoosted {
                        Image(systemName: "pin.fill").font(.caption).foregroundStyle(Theme.orange)
                    }
                }
                Label(post.address, systemImage: "mappin.and.ellipse")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Label("\(post.lostAt.relativeText)走失", systemImage: "clock")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    if post.isWithinGolden24h {
                        TagLabel(text: "黃金 24H", color: Theme.lostRed, filled: true)
                    }
                    if post.reward > 0 {
                        TagLabel(text: "懸賞 \(post.reward.currencyText)", color: Theme.orange)
                    }
                    if isMine {
                        TagLabel(text: "我的協尋", color: Theme.navy)
                    }
                }
            }
            Spacer(minLength: 0)
            PetPhotoView(photoID: post.photoIDs.first, species: post.traits.species, colors: post.traits.colors)
                .frame(width: 92, height: 92)
        }
        .padding(14)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(post.isWithinGolden24h ? Theme.lostRed.opacity(0.5) : Theme.orange.opacity(0.35), lineWidth: 1.5)
        )
        .contentShape(Rectangle())
    }
}
