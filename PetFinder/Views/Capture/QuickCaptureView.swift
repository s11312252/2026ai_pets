import SwiftUI
import PhotosUI

/// 路人端隨手拍：強制原生相機 → 嵌入防弊浮水印 → AI 特徵提取 → 送出後雙端比對
struct QuickCaptureView: View {
    private enum Stage {
        case capture
        case form
        case done(SightingSubmission)
    }

    @Environment(AppStore.self) private var store
    @Environment(AppRouter.self) private var router
    @Environment(LocationManager.self) private var location
    @Environment(\.dismiss) private var dismiss

    /// 實機一律強制用相機（防盜圖）。模擬器的虛擬相機只拍得到灰色畫面，改用相簿方便測試。
    private static var usesCamera: Bool {
        #if targetEnvironment(simulator)
        false
        #else
        CameraPicker.isAvailable
        #endif
    }

    @State private var stage: Stage = .capture
    @State private var showCamera = false
    @State private var libraryItem: PhotosPickerItem?

    @State private var original: UIImage?
    @State private var stamped: UIImage?
    @State private var capturedAt = Date()
    @State private var coordinate = Coordinate.taichung
    @State private var usedFallbackLocation = false
    @State private var verificationCode = ""
    @State private var analysis: AIAnalysis?
    @State private var isAnalyzing = false

    @State private var kind: SightingKind = .suspectedLost
    @State private var species: Species = .cat
    @State private var colors: Set<FurColor> = []
    @State private var collar: CollarStatus = .unknown
    @State private var marks: Set<SpecialMark> = []
    @State private var note = ""
    @State private var city = "臺中市"
    @State private var address = ""

    var body: some View {
        NavigationStack {
            Group {
                switch stage {
                case .capture: captureLanding
                case .form: form
                case .done(let result): doneView(result)
                }
            }
            .navigationTitle("隨手拍回報")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("關閉") { dismiss() }
                }
            }
        }
        .fullScreenCover(isPresented: $showCamera) {
            CameraPicker { image in
                showCamera = false
                Task { await process(image) }
            } onCancel: {
                showCamera = false
            }
            .ignoresSafeArea()
        }
        .onAppear {
            if Self.usesCamera && original == nil { showCamera = true }
        }
        .onChange(of: libraryItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                    await process(image)
                }
            }
        }
    }

    // MARK: - 1. 拍照

    private var captureLanding: some View {
        VStack(spacing: 24) {
            Spacer()
            ZStack {
                Circle().fill(Theme.orange.opacity(0.15)).frame(width: 140, height: 140)
                Image(systemName: "camera.viewfinder").font(.system(size: 60)).foregroundStyle(Theme.orange)
            }
            Text("看到疑似走失、流浪或受傷的動物？").font(.title3.bold())
            VStack(alignment: .leading, spacing: 12) {
                Label("只能使用 App 內相機拍攝，防止盜圖", systemImage: "lock.shield.fill")
                Label("自動嵌入時間、GPS、裝置 ID 防偽浮水印", systemImage: "seal.fill")
                Label("AI 立即比對所有協尋文並通知飼主", systemImage: "sparkles")
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
            Spacer()
            if Self.usesCamera {
                Button {
                    showCamera = true
                } label: {
                    Label("開啟相機", systemImage: "camera.fill").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            } else {
                #if targetEnvironment(simulator)
                PhotosPicker(selection: $libraryItem, matching: .images) {
                    Label("模擬器沒有相機：從相簿選擇（僅供測試）", systemImage: "photo.on.rectangle")
                        .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                #else
                Text("此裝置沒有相機，無法回報目擊").foregroundStyle(.secondary)
                #endif
            }
        }
        .padding(24)
    }

    private func process(_ image: UIImage) async {
        let upright = image.resized(maxDimension: 1600)
        capturedAt = .now
        original = upright
        if let gps = location.coordinate, gps.isInTaiwan {
            coordinate = gps
            usedFallbackLocation = false
        } else {
            coordinate = location.bestCoordinate
            usedFallbackLocation = true
        }
        let deviceID = Watermark.deviceID
        verificationCode = Watermark.verificationCode(date: capturedAt, coordinate: coordinate, deviceID: deviceID)
        stamped = Watermark.apply(to: upright, date: capturedAt, coordinate: coordinate, deviceID: deviceID, code: verificationCode)
        stage = .form

        isAnalyzing = true
        async let place = LocationManager.reverseGeocode(coordinate)
        // 用未加浮水印的原圖做 AI 分析，避免浮水印干擾特徵向量
        let result = await PetAI.analyze(upright)
        analysis = result
        if let detected = result.species { species = detected }
        colors = result.colors
        isAnalyzing = false
        if let place = await place {
            if Taiwan.cities.contains(place.city) { city = place.city }
            address = place.address
        }
    }

    // MARK: - 2. 填寫

    private var form: some View {
        Form {
            Section {
                if let stamped {
                    Image(uiImage: stamped)
                        .resizable()
                        .scaledToFit()
                        .frame(maxHeight: 320)
                        .frame(maxWidth: .infinity)
                        .listRowInsets(EdgeInsets())
                }
                Label("防偽浮水印已嵌入 · 驗證碼 \(verificationCode)", systemImage: "checkmark.seal.fill")
                    .font(.footnote)
                    .foregroundStyle(Theme.green)
                if isAnalyzing {
                    HStack {
                        ProgressView()
                        Text("AI 正在框選動物、分析毛色與建立特徵向量…").font(.footnote).foregroundStyle(.secondary)
                    }
                } else if let analysis {
                    Label("AI 初判：\(analysis.summary)", systemImage: "sparkles")
                        .font(.footnote)
                        .foregroundStyle(Theme.orange)
                }
            }

            Section("狀況") {
                Picker("類型", selection: $kind) {
                    ForEach(SightingKind.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
            }

            Section("特徵（AI 已預填，可修改）") {
                Picker("類別", selection: $species) {
                    ForEach(Species.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                VStack(alignment: .leading, spacing: 8) {
                    Text("毛色").font(.subheadline).foregroundStyle(.secondary)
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
                TextField("描述（例如：小三花貓，在水溝旁發現，親人給摸，脖子上有橘色鈴鐺）", text: $note, axis: .vertical)
                    .lineLimit(3...5)
            }

            Section {
                Picker("縣市", selection: $city) {
                    ForEach(Taiwan.cities, id: \.self) { Text($0).tag($0) }
                }
                TextField("地點描述", text: $address)
                LabeledContent("GPS", value: coordinate.shortText)
                LabeledContent("拍攝時間", value: capturedAt.fullText)
            } header: {
                Text("目擊地點")
            } footer: {
                if usedFallbackLocation {
                    Text("目前沒有台灣境內的 GPS 定位（例如在模擬器上），示範時改用台中預設位置。實機會使用真實 GPS。")
                } else {
                    Text("GPS 與時間已寫入浮水印，無法修改。")
                }
            }

            Section {
                Button {
                    submit()
                } label: {
                    Text("送出回報，讓 AI 比對").font(.headline).frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(isAnalyzing)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
        }
    }

    private func submit() {
        let sighting = Sighting(
            reporterID: store.profile.id, reporterName: store.profile.name, reporterContact: store.profile.contact,
            kind: kind, traits: PetTraits(species: species, colors: colors, collar: collar, marks: marks),
            note: note.isEmpty ? "\(species.rawValue)，\(kind.rawValue)" : note,
            seenAt: capturedAt, city: city, address: address.isEmpty ? city : address, coordinate: coordinate,
            deviceID: Watermark.deviceID, verificationCode: verificationCode,
            featurePrint: analysis?.featurePrint
        )
        let result = store.submitSighting(sighting, photo: stamped)
        withAnimation { stage = .done(result) }
    }

    // MARK: - 3. 結果

    private func doneView(_ result: SightingSubmission) -> some View {
        ScrollView {
            VStack(spacing: 18) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 76))
                    .foregroundStyle(Theme.green)
                    .symbolEffect(.bounce, value: true)
                    .padding(.top, 30)
                Text("回報成功！").font(.title.bold())
                Text("AI 已比對 \(result.comparedCount) 則協尋中的遺失文")
                    .foregroundStyle(.secondary)

                if !result.matchedMine.isEmpty {
                    resultCard(
                        symbol: "exclamationmark.bubble.fill", color: Theme.lostRed,
                        title: "這可能是您的「\(result.matchedMine.map(\.petName).joined(separator: "、"))」！",
                        detail: "AI 助理已在訊息區傳送配對卡片，請確認。"
                    )
                }
                if !result.matchedOthers.isEmpty {
                    resultCard(
                        symbol: "bell.badge.fill", color: Theme.orange,
                        title: "找到 \(result.matchedOthers.count) 則相似度 ≥ 75% 的協尋文",
                        detail: "\(result.matchedOthers.map(\.petName).joined(separator: "、")) 的飼主已收到通知。若確認是牠，您會獲得 \(Rewards.confirmedSightingCoins) Coin 與 \(Rewards.confirmedSightingExp) 經驗值。"
                    )
                }
                if result.matchedMine.isEmpty && result.matchedOthers.isEmpty {
                    resultCard(
                        symbol: "photo.stack.fill", color: Theme.sightingYellow,
                        title: "目前沒有相符的協尋文",
                        detail: "照片已收錄到「路人拍的全部走失寵物」，飼主可以自行翻找；之後有新的協尋文也會自動比對。"
                    )
                }
                resultCard(
                    symbol: "checklist", color: Theme.green,
                    title: "每日任務「拍一隻動物」已完成",
                    detail: "到「我的 → 任務區」領取獎勵。"
                )

                VStack(spacing: 10) {
                    Button {
                        dismiss()
                        router.openChat()
                    } label: {
                        Text("查看 AI 助理訊息").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    Button {
                        reset()
                    } label: {
                        Text("再拍一張").frame(maxWidth: .infinity).padding(.vertical, 6)
                    }
                    .buttonStyle(.bordered)
                }
                .controlSize(.large)
            }
            .padding(24)
        }
    }

    private func resultCard(symbol: String, color: Color, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol).font(.title2).foregroundStyle(color).frame(width: 32)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding()
        .background(color.opacity(0.1), in: RoundedRectangle(cornerRadius: 14))
    }

    private func reset() {
        original = nil
        stamped = nil
        analysis = nil
        note = ""
        marks = []
        collar = .unknown
        libraryItem = nil
        stage = .capture
        if Self.usesCamera { showCamera = true }
    }
}
