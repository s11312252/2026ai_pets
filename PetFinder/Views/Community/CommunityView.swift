import SwiftUI

/// 浪浪領養 / 社區散養回報區。
/// 「待領養」與「社區散養（剪耳貓、放養犬）」分開，避免散養貓被誤認為走失、或家貓被誤認為可領養。
struct CommunityView: View {
    @Environment(AppStore.self) private var store
    @Environment(AppRouter.self) private var router
    @Environment(LocationManager.self) private var location
    @State private var kind: CommunityKind = .adoption
    @State private var city: String?
    @State private var didPickCity = false
    @State private var showNewPost = false

    var body: some View {
        @Bindable var router = router
        let items = store.community
            .filter { $0.kind == kind && (city == nil || $0.city == city) }
            .sorted { $0.lastSeenAt > $1.lastSeenAt }

        NavigationStack(path: $router.communityPath) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text(kind == .adoption ? "浪浪收養中" : "散養浪浪點名")
                            .font(.title2.bold())
                            .foregroundStyle(Theme.orange)
                        Image(systemName: "pawprint.fill").foregroundStyle(Theme.orange)
                        Spacer()
                        Menu {
                            Button("全部地區") { city = nil }
                            ForEach(Taiwan.cities, id: \.self) { c in
                                Button(c) { city = c }
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Text(city ?? "請選擇地區")
                                Image(systemName: "chevron.down.square.fill")
                            }
                            .font(.subheadline)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Theme.card, in: RoundedRectangle(cornerRadius: 8))
                        }
                    }

                    Picker("分類", selection: $kind) {
                        ForEach(CommunityKind.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)

                    if kind == .community {
                        Label("這裡都是經群眾回報、長期固定生活在該區域的散養動物，不是走失動物，請勿任意帶走。", systemImage: "info.circle.fill")
                            .font(.footnote)
                            .foregroundStyle(Theme.green)
                            .padding(10)
                            .background(Theme.green.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
                    }

                    if items.isEmpty {
                        ContentUnavailableView(
                            city.map { "\($0)目前沒有資料" } ?? "目前沒有資料",
                            systemImage: "pawprint",
                            description: Text("按右下角 ＋ 發布第一則吧！")
                        )
                    }

                    ForEach(items) { animal in
                        NavigationLink(value: Route.community(animal.id)) {
                            CommunityCard(animal: animal)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal)
                .padding(.bottom, 80)
            }
            .background(Theme.background)
            .overlay(alignment: .bottomTrailing) {
                FloatingButton(symbol: "plus", title: nil) { showNewPost = true }
            }
            .reservesBottomBarSpace()
            .navigationTitle("浪浪領養")
            .navigationBarTitleDisplayMode(.inline)
            .appToolbar()
            .routeDestinations()
            .sheet(isPresented: $showNewPost) {
                NewCommunityPostView(initialKind: kind)
            }
            .onAppear(perform: pickCityFromGPS)
            .onChange(of: location.currentCity) { _, _ in pickCityFromGPS() }
        }
    }

    /// App 會根據使用者當前 GPS 定位自動選好地區標籤
    private func pickCityFromGPS() {
        guard !didPickCity, let current = location.currentCity, store.community.contains(where: { $0.city == current }) else { return }
        didPickCity = true
        city = current
    }
}

struct CommunityCard: View {
    var animal: CommunityAnimal

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            PetPhotoView(photoID: animal.photoID, species: animal.traits.species, colors: animal.traits.colors)
                .frame(width: 110, height: 110)
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(animal.kind == .adoption ? animal.traits.breed : animal.name)
                        .font(.headline)
                    if animal.isEarTipped { TagLabel(text: "剪耳", color: Theme.green) }
                }
                if animal.kind == .adoption {
                    Text("\(animal.name) · \(animal.ageText)").font(.subheadline)
                    Text(animal.personality).font(.subheadline).foregroundStyle(.secondary)
                    HStack {
                        TagLabel(text: animal.neutered ? "已結紮" : "未結紮", color: animal.neutered ? Theme.green : .gray)
                        TagLabel(text: animal.publisherRole, color: Theme.navy)
                    }
                } else {
                    Label(animal.haunt, systemImage: "mappin.circle").font(.subheadline).foregroundStyle(.secondary)
                    if let fed = animal.lastFedAt, Calendar.current.isDateInToday(fed) {
                        Label("今日已餵食（\(fed.relativeText)）", systemImage: "fork.knife").font(.subheadline).foregroundStyle(Theme.green)
                    } else {
                        Label("今天還沒有人回報餵食", systemImage: "fork.knife").font(.subheadline).foregroundStyle(.orange)
                    }
                    Text("現蹤：\(animal.lastSeenAt.relativeText)").font(.caption).foregroundStyle(.secondary)
                }
                Text("\(animal.createdAt.formatted(.dateTime.year().month().day().locale(Locale(identifier: "zh_Hant_TW")))) \(animal.city)\(animal.district)")
                    .font(.caption)
                    .foregroundStyle(Theme.orange)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
