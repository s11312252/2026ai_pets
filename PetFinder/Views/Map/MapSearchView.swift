import SwiftUI
import MapKit

enum MapSelection: Identifiable, Hashable {
    case post(UUID)
    case cluster(UUID)
    case community(UUID)
    var id: Self { self }
}

/// 地圖搜尋：紅框 = 飼主遺失、黃框 = 路人目擊（已做時間軸聚合），點錨點拉出底層彈窗
struct MapSearchView: View {
    @Environment(AppStore.self) private var store
    @Environment(AppRouter.self) private var router
    @Environment(LocationManager.self) private var location

    @State private var position: MapCameraPosition = .region(
        MKCoordinateRegion(center: Coordinate.taichung.clCoordinate, latitudinalMeters: 9000, longitudinalMeters: 9000)
    )
    @State private var selection: MapSelection?
    @State private var showLost = true
    @State private var showSightings = true
    @State private var showCommunity = false
    @State private var showFilter = false
    @State private var didCenter = false

    var body: some View {
        @Bindable var router = router
        @Bindable var store = store
        let posts = showLost ? store.mapPosts() : []
        let clusters = showSightings ? TrackAggregator.clusters(from: store.mapSightings()) : []
        let animals = showCommunity ? store.community.filter { $0.kind == .community } : []

        NavigationStack(path: $router.mapPath) {
            Map(position: $position) {
                UserAnnotation()
                ForEach(animals) { animal in
                    Annotation(animal.name, coordinate: animal.coordinate.clCoordinate) {
                        PetPin(photoID: animal.photoID, species: animal.traits.species, colors: animal.traits.colors,
                               borderColor: Theme.green, isSelected: selection == .community(animal.id))
                            .onTapGesture { selection = .community(animal.id) }
                    }
                }
                ForEach(clusters) { cluster in
                    let latest = cluster.latest
                    Annotation(cluster.count > 1 ? "目擊 ×\(cluster.count)" : "目擊", coordinate: latest.coordinate.clCoordinate) {
                        PetPin(photoID: latest.photoID, species: latest.traits.species, colors: latest.traits.colors,
                               borderColor: Theme.sightingYellow, count: cluster.count, isSelected: selection == .cluster(cluster.id))
                            .onTapGesture { selection = .cluster(cluster.id) }
                    }
                }
                ForEach(posts) { post in
                    Annotation(post.petName, coordinate: post.coordinate.clCoordinate) {
                        PetPin(photoID: post.photoIDs.first, species: post.traits.species, colors: post.traits.colors,
                               borderColor: Theme.lostRed, isSelected: selection == .post(post.id))
                            .onTapGesture { selection = .post(post.id) }
                    }
                }
            }
            .mapStyle(.standard(pointsOfInterest: .excludingAll))
            .mapControls {
                MapUserLocationButton()
                MapCompass()
                MapScaleView()
            }
            .reservesBottomBarSpace()
            .safeAreaInset(edge: .top) {
                VStack(spacing: 8) {
                    SearchBar(text: $store.filter.keyword, filterCount: store.filter.activeCount) { showFilter = true }
                    HStack(spacing: 8) {
                        layerToggle("遺失 \(posts.count)", color: Theme.lostRed, isOn: $showLost)
                        layerToggle("目擊 \(clusters.count)", color: Theme.sightingYellow, isOn: $showSightings)
                        layerToggle("散養", color: Theme.green, isOn: $showCommunity)
                        Spacer()
                    }
                }
                .padding(.horizontal)
                .padding(.vertical, 8)
                .background(.thinMaterial)
            }
            .navigationTitle("地圖搜尋")
            .toolbar(.hidden, for: .navigationBar)
            .routeDestinations()
            .sheet(item: $selection) { item in
                MapSelectionSheet(selection: item, clusters: clusters) { route in
                    selection = nil
                    router.mapPath.append(route)
                }
                .presentationDetents([.height(330), .large])
                .presentationBackgroundInteraction(.enabled(upThrough: .height(330)))
            }
            .sheet(isPresented: $showFilter) { FilterView() }
            .onAppear {
                store.advanceTask(.hotspot)
                if !didCenter, let c = location.coordinate, c.isInTaiwan {
                    didCenter = true
                    position = .region(MKCoordinateRegion(center: c.clCoordinate, latitudinalMeters: 5000, longitudinalMeters: 5000))
                }
            }
        }
    }

    private func layerToggle(_ title: String, color: Color, isOn: Binding<Bool>) -> some View {
        Button {
            withAnimation { isOn.wrappedValue.toggle() }
        } label: {
            HStack(spacing: 5) {
                Circle().strokeBorder(color, lineWidth: 3).frame(width: 14, height: 14)
                Text(title)
            }
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Capsule().fill(isOn.wrappedValue ? color.opacity(0.18) : Color(.tertiarySystemFill)))
            .foregroundStyle(isOn.wrappedValue ? .primary : .secondary)
        }
        .buttonStyle(.plain)
    }
}

/// 點擊錨點後拉出的底層彈窗
struct MapSelectionSheet: View {
    var selection: MapSelection
    var clusters: [SightingCluster]
    var open: (Route) -> Void

    @Environment(AppStore.self) private var store

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                switch selection {
                case .post(let id):
                    if let post = store.post(id) { postContent(post) }
                case .cluster(let id):
                    if let cluster = clusters.first(where: { $0.id == id }) { clusterContent(cluster) }
                case .community(let id):
                    if let animal = store.animal(id) { communityContent(animal) }
                }
            }
            .padding()
        }
    }

    private func postContent(_ post: LostPost) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 14) {
                PetPhotoView(photoID: post.photoIDs.first, species: post.traits.species, colors: post.traits.colors)
                    .frame(width: 96, height: 96)
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(post.petName).font(.title2.bold())
                        TagLabel(text: "遺失", color: Theme.lostRed, filled: true)
                    }
                    Text(post.subtitle).foregroundStyle(.secondary)
                    if post.reward > 0 {
                        TagLabel(text: "懸賞 \(post.reward.currencyText)", color: Theme.orange)
                    }
                }
            }
            InfoRow(symbol: "mappin.circle.fill", title: "最後位置", value: post.address)
            InfoRow(symbol: "list.bullet", title: "特徵", value: "\(post.traits.colorText) · \(post.featuresText)")
            InfoRow(symbol: "text.bubble.fill", title: "主人留言", value: post.ownerMessage)
            HStack {
                Button { open(.lostPost(post.id)) } label: {
                    Text("查看詳情").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                Button { open(.pathForPost(post.id)) } label: {
                    Label("路徑分析", systemImage: "point.topleft.down.to.point.bottomright.curvepath.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
            }
            .controlSize(.large)
        }
    }

    private func clusterContent(_ cluster: SightingCluster) -> some View {
        let sorted = cluster.sightings.sorted { $0.seenAt > $1.seenAt }
        let linkedPost = cluster.linkedLostPostID.flatMap(store.post)
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(cluster.count > 1 ? "路人目擊 ×\(cluster.count)" : "路人目擊").font(.title2.bold())
                TagLabel(text: cluster.latest.kind.rawValue, color: Theme.sightingYellow, filled: true)
            }
            if let linkedPost {
                Label("飼主已確認是「\(linkedPost.petName)」", systemImage: "checkmark.seal.fill")
                    .foregroundStyle(Theme.green)
                    .font(.subheadline.bold())
            } else if cluster.count > 1 {
                Text("AI 判斷這 \(cluster.count) 筆目擊可能是同一隻動物（同物種、毛色相近、距離與時間接近），已在地圖上聚合顯示。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            ForEach(sorted) { sighting in
                Button { open(.sighting(sighting.id)) } label: {
                    HStack(spacing: 12) {
                        PetPhotoView(photoID: sighting.photoID, species: sighting.traits.species, colors: sighting.traits.colors, cornerRadius: 8)
                            .frame(width: 56, height: 56)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(sighting.note).font(.subheadline).lineLimit(2)
                            Text("\(sighting.seenAt.relativeText) · \(sighting.source.rawValue)")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                    }
                }
                .buttonStyle(.plain)
            }
            if let linkedPost {
                Button { open(.pathForPost(linkedPost.id)) } label: {
                    Label("路徑分析", systemImage: "point.topleft.down.to.point.bottomright.curvepath.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            } else if cluster.count > 1 {
                Button { open(.pathForSightings(cluster.sightings.map(\.id))) } label: {
                    Label("路徑分析", systemImage: "point.topleft.down.to.point.bottomright.curvepath.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }
        }
    }

    private func communityContent(_ animal: CommunityAnimal) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 14) {
                PetPhotoView(photoID: animal.photoID, species: animal.traits.species, colors: animal.traits.colors)
                    .frame(width: 96, height: 96)
                VStack(alignment: .leading, spacing: 4) {
                    Text(animal.name).font(.title2.bold())
                    TagLabel(text: "社區散養・非走失", color: Theme.green, filled: true)
                    Text("固定出沒：\(animal.haunt)").font(.subheadline).foregroundStyle(.secondary)
                }
            }
            Button { open(.community(animal.id)) } label: {
                Text("查看動態").frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
        }
    }
}
