import SwiftUI
import MapKit

/// 寵物詳情：照片、名字、最後位置、特徵、主人留言、懸賞、目擊線索、路徑分析
struct LostPostDetailView: View {
    var postID: UUID

    @Environment(AppStore.self) private var store
    @Environment(AppRouter.self) private var router
    @State private var showGuide = false
    @State private var showFoundConfirm = false

    var body: some View {
        if let post = store.post(postID) {
            content(post)
        } else {
            ContentUnavailableView("找不到這則協尋文", systemImage: "questionmark.circle")
        }
    }

    private func content(_ post: LostPost) -> some View {
        let isMine = store.isMine(post)
        let points = store.trackPoints(for: post)
        let clues = points.filter { !$0.isLostPoint }

        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                photos(post)

                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(post.petName).font(.largeTitle.bold())
                            if post.isFound {
                                TagLabel(text: "已尋回", color: Theme.green, symbol: "house.fill", filled: true)
                            } else if post.isWithinGolden24h {
                                TagLabel(text: "黃金 24H", color: Theme.lostRed, filled: true)
                            }
                        }
                        Text(post.subtitle).foregroundStyle(.secondary)
                    }

                    if post.reward > 0 {
                        HStack {
                            Image(systemName: "gift.fill")
                            Text("懸賞 \(post.reward.currencyText)").bold()
                            Spacer()
                            Text("確認尋回後由飼主支付").font(.caption)
                        }
                        .foregroundStyle(Theme.orange)
                        .padding(12)
                        .background(Theme.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
                    }

                    Divider()

                    VStack(alignment: .leading, spacing: 10) {
                        InfoRow(symbol: "mappin.circle.fill", title: "最後位置", value: post.address)
                        InfoRow(symbol: "clock.fill", title: "走失時間", value: "\(post.lostAt.fullText)（\(post.lostAt.relativeText)）")
                        InfoRow(symbol: "list.bullet", title: "特徵", value: featureText(post))
                        InfoRow(symbol: "text.bubble.fill", title: "主人留言", value: post.ownerMessage.isEmpty ? "—" : post.ownerMessage)
                        if isMine || clues.contains(where: \.isConfirmed) {
                            InfoRow(symbol: "phone.fill", title: "聯絡", value: "\(post.ownerName) \(post.ownerContact)")
                        }
                    }

                    miniMap(post)

                    NavigationLink(value: Route.pathForPost(post.id)) {
                        Label("路徑分析（\(clues.count) 個目擊點）", systemImage: "point.topleft.down.to.point.bottomright.curvepath.fill")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)

                    cluesSection(clues)

                    if isMine && !post.isFound {
                        ownerActions(post)
                    } else if !post.isFound {
                        Button {
                            router.showCapture = true
                        } label: {
                            Label("我有看到牠！拍照回報", systemImage: "camera.fill")
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                    }
                }
                .padding()
            }
            .padding(.bottom, 16)
        }
        .background(Theme.background)
        .navigationTitle(post.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    store.toggleFavorite(post.id)
                } label: {
                    Image(systemName: store.profile.favoritePostIDs.contains(post.id) ? "heart.fill" : "heart")
                }
                .accessibilityLabel("收藏")
                ShareLink(item: shareText(post)) {
                    Image(systemName: "square.and.arrow.up")
                }
            }
        }
        .onAppear { store.recordView(of: post.id) }
        .fullScreenCover(isPresented: $showGuide) { GoldenGuideView() }
        .confirmationDialog("確定「\(post.petName)」已經回家了嗎？", isPresented: $showFoundConfirm, titleVisibility: .visible) {
            Button("是的，已經找到了！") { store.markFound(post.id) }
        }
    }

    @ViewBuilder
    private func photos(_ post: LostPost) -> some View {
        if post.photoIDs.count > 1 {
            TabView {
                ForEach(post.photoIDs, id: \.self) { id in
                    PetPhotoView(photoID: id, species: post.traits.species, colors: post.traits.colors, cornerRadius: 0)
                }
            }
            .tabViewStyle(.page)
            .frame(height: 320)
        } else {
            PetPhotoView(photoID: post.photoIDs.first, species: post.traits.species, colors: post.traits.colors, cornerRadius: 0)
                .frame(height: 320)
                .frame(maxWidth: .infinity)
                .clipped()
        }
    }

    private func miniMap(_ post: LostPost) -> some View {
        Map(initialPosition: .region(MKCoordinateRegion(center: post.coordinate.clCoordinate, latitudinalMeters: 1500, longitudinalMeters: 1500))) {
            Annotation(post.petName, coordinate: post.coordinate.clCoordinate) {
                PetPin(photoID: post.photoIDs.first, species: post.traits.species, colors: post.traits.colors, borderColor: Theme.lostRed)
            }
        }
        .frame(height: 160)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private func cluesSection(_ clues: [TrackPoint]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("目擊線索").font(.headline)
            if clues.isEmpty {
                Text("目前還沒有相符的目擊回報。AI 會持續比對，有消息會立刻通知飼主。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            ForEach(clues) { clue in
                if let sighting = store.sighting(clue.id) {
                    NavigationLink(value: Route.sighting(sighting.id)) {
                        HStack(spacing: 12) {
                            PetPhotoView(photoID: sighting.photoID, species: sighting.traits.species, colors: sighting.traits.colors, cornerRadius: 8)
                                .frame(width: 52, height: 52)
                            VStack(alignment: .leading, spacing: 3) {
                                HStack {
                                    TagLabel(text: clue.label, color: clue.isConfirmed ? Theme.green : Theme.sightingYellow)
                                    Text(sighting.seenAt.relativeText).font(.caption).foregroundStyle(.secondary)
                                }
                                Text(sighting.address).font(.subheadline).lineLimit(1)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                        }
                        .padding(10)
                        .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func ownerActions(_ post: LostPost) -> some View {
        VStack(spacing: 10) {
            Text("飼主專區").font(.headline).frame(maxWidth: .infinity, alignment: .leading)
            Button {
                showGuide = true
            } label: {
                Label("黃金 24 小時搜救指南", systemImage: "cross.case.fill").frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            NavigationLink(value: Route.coins) {
                Label("用 Coin 置頂或加碼懸賞", systemImage: "dollarsign.circle").frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            Button {
                showFoundConfirm = true
            } label: {
                Label("已經找到了！", systemImage: "house.fill").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.green)
        }
        .controlSize(.large)
    }

    private func featureText(_ post: LostPost) -> String {
        var parts = ["毛色：\(post.traits.colorText)", "項圈：\(post.traits.collar.rawValue)"]
        if !post.traits.marks.isEmpty {
            parts.append(SpecialMark.allCases.filter(post.traits.marks.contains).map(\.rawValue).joined(separator: "、"))
        }
        if !post.featuresText.isEmpty { parts.append(post.featuresText) }
        return parts.joined(separator: "\n")
    }

    private func shareText(_ post: LostPost) -> String {
        var text = "【協尋】\(post.title)（\(post.subtitle)）\n\(post.lostAt.fullText) 於 \(post.address) 走失。\n特徵：\(post.traits.colorText)，\(post.featuresText)"
        if post.reward > 0 { text += "\n懸賞 \(post.reward.currencyText)" }
        text += "\n看到請用「尋回走失動物」App 拍照回報，AI 會幫忙通知飼主！"
        return text
    }
}
