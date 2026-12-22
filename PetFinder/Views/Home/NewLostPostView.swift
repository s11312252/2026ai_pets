import SwiftUI
import PhotosUI

/// 飼主端：發布遺失協尋文（多角度照片 + 特徵），送出後強制彈出黃金 24 小時搜救指南
struct NewLostPostView: View {
    @Environment(AppStore.self) private var store
    @Environment(LocationManager.self) private var location
    @Environment(\.dismiss) private var dismiss

    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var images: [UIImage] = []
    @State private var analysis: AIAnalysis?
    @State private var isAnalyzing = false

    @State private var petName = ""
    @State private var species: Species = .cat
    @State private var breed = ""
    @State private var gender: Gender = .male
    @State private var ageText = ""
    @State private var colors: Set<FurColor> = []
    @State private var collar: CollarStatus = .unknown
    @State private var marks: Set<SpecialMark> = []
    @State private var featuresText = ""
    @State private var lostAt = Date()
    @State private var city = "臺中市"
    @State private var address = ""
    @State private var coordinate: Coordinate?
    @State private var reward = 0
    @State private var ownerMessage = ""
    @State private var contact = ""

    @State private var showLocationPicker = false
    @State private var isSubmitting = false
    @State private var showGuide = false

    private var canSubmit: Bool {
        !petName.trimmingCharacters(in: .whitespaces).isEmpty && !address.isEmpty && !isSubmitting
    }

    var body: some View {
        NavigationStack {
            Form {
                photoSection

                Section("基本資料") {
                    TextField("寵物小名（例如：阿寶）", text: $petName)
                    Picker("類別", selection: $species) {
                        ForEach(Species.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    TextField("品種（例如：布偶貓、柴犬、米克斯）", text: $breed)
                    Picker("性別", selection: $gender) {
                        ForEach(Gender.allCases) { Text($0.rawValue).tag($0) }
                    }
                    TextField("年齡（例如：2歲）", text: $ageText)
                }

                Section("外觀特徵") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("毛色（可複選）").font(.subheadline).foregroundStyle(.secondary)
                        FurColorPicker(selection: $colors)
                    }
                    .padding(.vertical, 4)
                    Picker("項圈", selection: $collar) {
                        ForEach(CollarStatus.allCases) { Text($0.rawValue).tag($0) }
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        Text("特殊標記").font(.subheadline).foregroundStyle(.secondary)
                        SpecialMarkPicker(selection: $marks)
                    }
                    .padding(.vertical, 4)
                    TextField("其他特徵（體重、眼睛顏色、尾巴…）", text: $featuresText, axis: .vertical)
                        .lineLimit(2...4)
                }

                Section("走失資訊") {
                    DatePicker("走失時間", selection: $lostAt, in: ...Date())
                    Picker("縣市", selection: $city) {
                        ForEach(Taiwan.cities, id: \.self) { Text($0).tag($0) }
                    }
                    TextField("走失地點（例如：北區崇德路二段）", text: $address)
                    Button {
                        showLocationPicker = true
                    } label: {
                        Label(coordinate.map { "地圖位置：\($0.shortText)" } ?? "在地圖上標記位置", systemImage: "mappin.and.ellipse")
                    }
                    Button {
                        Task { await useCurrentLocation() }
                    } label: {
                        Label("使用目前 GPS 位置", systemImage: "location.fill")
                    }
                }

                Section {
                    Stepper(value: $reward, in: 0...100_000, step: 500) {
                        HStack {
                            Text("懸賞金")
                            Spacer()
                            Text(reward == 0 ? "不設定" : reward.currencyText).foregroundStyle(Theme.orange)
                        }
                    }
                    TextField("給路人的留言", text: $ownerMessage, axis: .vertical)
                        .lineLimit(2...4)
                    TextField("聯絡方式（確認目擊後才會公開）", text: $contact)
                } header: {
                    Text("懸賞與留言")
                } footer: {
                    Text("送出後 AI 會立刻比對所有路人目擊與爬蟲匯整資訊，相似度達 75% 會在訊息區通知您。")
                }
            }
            .navigationTitle("發布協尋")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await submit() }
                    } label: {
                        if isSubmitting { ProgressView() } else { Text("發布").bold() }
                    }
                    .disabled(!canSubmit)
                }
            }
            .sheet(isPresented: $showLocationPicker) {
                LocationPickerView(initial: coordinate ?? location.bestCoordinate) { picked in
                    coordinate = picked
                    Task { await fillAddress(from: picked) }
                }
            }
            .fullScreenCover(isPresented: $showGuide, onDismiss: { dismiss() }) {
                GoldenGuideView()
            }
            .onChange(of: pickerItems) { _, items in
                Task { await loadImages(items) }
            }
            .onAppear {
                contact = store.profile.contact
                city = location.currentCity ?? store.profile.city
            }
            .interactiveDismissDisabled(isSubmitting)
        }
    }

    private var photoSection: some View {
        Section {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    PhotosPicker(selection: $pickerItems, maxSelectionCount: 5, matching: .images) {
                        VStack(spacing: 6) {
                            Image(systemName: "photo.badge.plus").font(.title2)
                            Text("多角度照片").font(.caption)
                        }
                        .frame(width: 92, height: 92)
                        .background(Theme.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                    }
                    ForEach(images.indices, id: \.self) { index in
                        Image(uiImage: images[index])
                            .resizable()
                            .scaledToFill()
                            .frame(width: 92, height: 92)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                }
                .padding(.vertical, 4)
            }
            if isAnalyzing {
                Label("AI 分析照片中…", systemImage: "sparkles").foregroundStyle(.secondary)
            } else if let analysis {
                Label("AI 初判：\(analysis.summary)", systemImage: "sparkles")
                    .font(.footnote)
                    .foregroundStyle(Theme.orange)
            }
        } header: {
            Text("照片")
        } footer: {
            Text("請上傳清晰的臉部與全身照，第一張照片會用來建立 AI 特徵向量。")
        }
    }

    private func loadImages(_ items: [PhotosPickerItem]) async {
        var loaded: [UIImage] = []
        for item in items {
            if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                loaded.append(image.resized(maxDimension: 1600))
            }
        }
        images = loaded
        guard let first = loaded.first else { analysis = nil; return }
        isAnalyzing = true
        let result = await PetAI.analyze(first)
        isAnalyzing = false
        analysis = result
        if let detected = result.species { species = detected }
        if colors.isEmpty { colors = result.colors }
    }

    private func useCurrentLocation() async {
        let c = location.bestCoordinate
        coordinate = c
        await fillAddress(from: c)
    }

    private func fillAddress(from c: Coordinate) async {
        if let place = await LocationManager.reverseGeocode(c) {
            if Taiwan.cities.contains(place.city) { city = place.city }
            address = place.address
        }
    }

    private func submit() async {
        isSubmitting = true
        let post = LostPost(
            ownerID: store.profile.id, ownerName: store.profile.name, ownerContact: contact,
            petName: petName.trimmingCharacters(in: .whitespaces), gender: gender, ageText: ageText,
            traits: PetTraits(species: species, breed: breed, colors: colors, collar: collar, marks: marks),
            featuresText: featuresText, ownerMessage: ownerMessage, lostAt: lostAt,
            city: city, address: address.hasPrefix(city) ? address : city + address,
            coordinate: coordinate ?? location.bestCoordinate, reward: reward
        )
        await store.publishLostPost(post, images: images)
        isSubmitting = false
        showGuide = true
    }
}

/// 黃金 24 小時搜救指南（強制置頂彈窗）
struct GoldenGuideView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("黃金 24 小時搜救指南")
                            .font(.largeTitle.bold())
                        Text("走失後的第一天最關鍵。照著下面的步驟做，同時 AI 會幫您比對所有目擊回報。")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(Array(GoldenGuide.steps.enumerated()), id: \.element.id) { index, step in
                        HStack(alignment: .top, spacing: 14) {
                            ZStack {
                                Circle().fill(Theme.orange.opacity(0.15)).frame(width: 44, height: 44)
                                Image(systemName: step.symbol).foregroundStyle(Theme.orange)
                            }
                            VStack(alignment: .leading, spacing: 4) {
                                Text("\(index + 1). \(step.title)").font(.headline)
                                Text(step.detail).font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .padding()
            }
            .safeAreaInset(edge: .bottom) {
                Button {
                    dismiss()
                } label: {
                    Text("我已了解，開始搜尋").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .padding()
                .background(.bar)
            }
        }
        .interactiveDismissDisabled()
    }
}
