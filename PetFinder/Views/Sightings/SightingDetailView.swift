import SwiftUI
import MapKit

struct SightingDetailView: View {
    var sightingID: UUID

    @Environment(AppStore.self) private var store
    @State private var showNewPost = false

    var body: some View {
        if let sighting = store.sighting(sightingID) {
            content(sighting)
        } else {
            ContentUnavailableView("找不到這筆目擊", systemImage: "questionmark.circle")
        }
    }

    private func content(_ sighting: Sighting) -> some View {
        let linkedPost = sighting.linkedLostPostID.flatMap(store.post)
        let myCandidates = store.myPosts
            .filter { !$0.isFound }
            .map { ($0, MatchingEngine.evaluate(lost: $0, sighting: sighting)) }
            .sorted { $0.1.score > $1.1.score }

        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                PetPhotoView(photoID: sighting.photoID, species: sighting.traits.species, colors: sighting.traits.colors, cornerRadius: 0, showsWholePhoto: true)
                    .frame(height: 340)
                    .frame(maxWidth: .infinity)
                    .clipped()

                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        TagLabel(text: sighting.kind.rawValue, color: sighting.kind == .injured ? Theme.lostRed : Theme.sightingYellow, filled: true)
                        TagLabel(text: sighting.source.rawValue, color: sighting.source.isCrawler ? Theme.navy : Theme.orange,
                                 symbol: sighting.source.isCrawler ? "globe" : "camera.fill")
                        Spacer()
                    }
                    Text(sighting.note).font(.title3)

                    if let linkedPost {
                        NavigationLink(value: Route.lostPost(linkedPost.id)) {
                            Label("飼主已確認是「\(linkedPost.petName)」 ›", systemImage: "checkmark.seal.fill")
                                .font(.subheadline.bold())
                                .foregroundStyle(Theme.green)
                        }
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        InfoRow(symbol: "clock.fill", title: "目擊時間", value: "\(sighting.seenAt.fullText)（\(sighting.seenAt.relativeText)）")
                        InfoRow(symbol: "mappin.circle.fill", title: "地點", value: sighting.address)
                        InfoRow(symbol: "pawprint.fill", title: "特徵",
                                value: "\(sighting.traits.species.rawValue) · \(sighting.traits.colorText) · 項圈\(sighting.traits.collar.rawValue)"
                                    + (sighting.traits.marks.isEmpty ? "" : " · " + SpecialMark.allCases.filter(sighting.traits.marks.contains).map(\.rawValue).joined(separator: "、")))
                        if sighting.source == .app {
                            InfoRow(symbol: "checkmark.seal.fill", title: "防偽驗證", value: "驗證碼 \(sighting.verificationCode)（時間、GPS、裝置 ID 已嵌入浮水印）")
                        }
                        InfoRow(symbol: "person.fill", title: "回報者",
                                value: linkedPost != nil && store.isMine(linkedPost!) ? "\(sighting.reporterName) \(sighting.reporterContact)" : "飼主確認後才會解鎖聯絡方式")
                    }

                    Map(initialPosition: .region(MKCoordinateRegion(center: sighting.coordinate.clCoordinate, latitudinalMeters: 1200, longitudinalMeters: 1200))) {
                        Annotation("目擊", coordinate: sighting.coordinate.clCoordinate) {
                            PetPin(photoID: sighting.photoID, species: sighting.traits.species, colors: sighting.traits.colors, borderColor: Theme.sightingYellow)
                        }
                    }
                    .frame(height: 170)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .allowsHitTesting(false)

                    if linkedPost == nil {
                        compareSection(sighting, candidates: myCandidates)
                    }
                }
                .padding(.horizontal)
            }
            .padding(.bottom, 16)
        }
        .background(Theme.background)
        .navigationTitle("目擊詳情")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showNewPost) { NewLostPostView() }
    }

    /// 人工比對：拿這筆目擊和「我的協尋文」比
    @ViewBuilder
    private func compareSection(_ sighting: Sighting, candidates: [(LostPost, MatchResult)]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("這是我的寵物嗎？").font(.headline)
            if candidates.isEmpty {
                Text("您目前沒有協尋中的寵物。若您的毛孩走失了，請先發布協尋文，AI 會自動比對。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Button("發布協尋文") { showNewPost = true }
                    .buttonStyle(.bordered)
            }
            ForEach(candidates, id: \.0.id) { post, result in
                HStack(spacing: 12) {
                    PetPhotoView(photoID: post.photoIDs.first, species: post.traits.species, colors: post.traits.colors, cornerRadius: 8)
                        .frame(width: 52, height: 52)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(post.petName).font(.subheadline.bold())
                        Text(result.score == 0 ? "物種不同或時間不符" : "AI 相似度 \(Int(result.score * 100))%")
                            .font(.caption)
                            .foregroundStyle(result.isMatch ? Theme.green : .secondary)
                    }
                    Spacer()
                    Button("是牠！") {
                        store.confirm(sightingID: sighting.id, postID: post.id)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(result.score == 0)
                }
                .padding(10)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
            }
        }
    }
}
