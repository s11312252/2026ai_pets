import SwiftUI
import PhotosUI

/// 發布送養，或替社區散養動物建檔（建檔模式不會拿去比對失主的遺失文，而是自動抓取當前定位）
struct NewCommunityPostView: View {
    var initialKind: CommunityKind

    @Environment(AppStore.self) private var store
    @Environment(LocationManager.self) private var location
    @Environment(\.dismiss) private var dismiss

    @State private var kind: CommunityKind = .adoption
    @State private var showCamera = false
    @State private var photoItem: PhotosPickerItem?
    @State private var photo: UIImage?
    @State private var name = ""
    @State private var species: Species = .cat
    @State private var breed = ""
    @State private var colors: Set<FurColor> = []
    @State private var ageText = ""
    @State private var personality = ""
    @State private var neutered = true
    @State private var earTipped = false
    @State private var city = "臺中市"
    @State private var district = ""
    @State private var haunt = ""
    @State private var fedNow = false
    @State private var role = "個人"

    private let roles = ["個人", "中途", "收容所", "愛心媽媽", "社區居民"]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("類型", selection: $kind) {
                        ForEach(CommunityKind.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                } footer: {
                    Text(kind == .adoption
                         ? "待領養：由中途、收容所或送養人發布。"
                         : "散養建檔：登記社區內長期由愛心媽媽餵養的剪耳貓、放養犬。不會被當成走失動物比對。")
                }

                Section("照片") {
                    if let photo {
                        Image(uiImage: photo).resizable().scaledToFill().frame(height: 200).clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    HStack {
                        if CameraPicker.isAvailable {
                            Button { showCamera = true } label: { Label("拍照", systemImage: "camera.fill") }
                                .buttonStyle(.bordered)
                        }
                        PhotosPicker(selection: $photoItem, matching: .images) {
                            Label("相簿", systemImage: "photo")
                        }
                        .buttonStyle(.bordered)
                    }
                }

                Section("基本資料") {
                    TextField(kind == .adoption ? "名字（例如：花花）" : "大家怎麼叫牠（例如：圖書館大橘）", text: $name)
                    Picker("類別", selection: $species) {
                        ForEach(Species.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    TextField("品種（例如：三花貓）", text: $breed)
                    VStack(alignment: .leading, spacing: 8) {
                        Text("毛色").font(.subheadline).foregroundStyle(.secondary)
                        FurColorPicker(selection: $colors)
                    }
                    .padding(.vertical, 4)
                    TextField("年齡（例如：1歲、約3歲）", text: $ageText)
                    TextField("個性（例如：活潑親人）", text: $personality)
                    Toggle("已結紮", isOn: $neutered)
                    Toggle("剪耳", isOn: $earTipped)
                }

                Section(kind == .adoption ? "送養地點" : "固定出沒點") {
                    Picker("縣市", selection: $city) {
                        ForEach(Taiwan.cities, id: \.self) { Text($0).tag($0) }
                    }
                    TextField("行政區（例如：沙鹿區）", text: $district)
                    TextField(kind == .adoption ? "中途 / 收容所名稱" : "出沒點（例如：圖書館大橋下）", text: $haunt)
                    if kind == .community {
                        Toggle("我剛剛餵食過", isOn: $fedNow)
                    }
                    Picker("發布身分", selection: $role) {
                        ForEach(roles, id: \.self) { Text($0) }
                    }
                }
            }
            .navigationTitle(kind == .adoption ? "發布送養" : "散養建檔")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("發布") { submit() }.bold().disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .fullScreenCover(isPresented: $showCamera) {
                CameraPicker { image in
                    photo = image.resized(maxDimension: 1600)
                    showCamera = false
                    Task { await analyze() }
                } onCancel: {
                    showCamera = false
                }
                .ignoresSafeArea()
            }
            .onChange(of: photoItem) { _, item in
                Task {
                    if let data = try? await item?.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                        photo = image.resized(maxDimension: 1600)
                        await analyze()
                    }
                }
            }
            .task {
                kind = initialKind
                if kind == .community { role = "愛心媽媽" }
                // 建檔模式自動抓取當前定位
                if let place = await LocationManager.reverseGeocode(location.bestCoordinate) {
                    if Taiwan.cities.contains(place.city) { city = place.city }
                    district = place.address.replacingOccurrences(of: place.city, with: "")
                }
            }
        }
    }

    private func analyze() async {
        guard let photo else { return }
        let result = await PetAI.analyze(photo)
        if let detected = result.species { species = detected }
        if colors.isEmpty { colors = result.colors }
    }

    private func submit() {
        var marks: Set<SpecialMark> = []
        if earTipped { marks.insert(.earTipped) }
        var animal = CommunityAnimal(
            kind: kind, name: name.trimmingCharacters(in: .whitespaces),
            traits: PetTraits(species: species, breed: breed.isEmpty ? species.rawValue : breed, colors: colors, marks: marks),
            ageText: ageText, personality: personality, neutered: neutered,
            city: city, district: district, haunt: haunt,
            coordinate: location.bestCoordinate,
            publisherName: store.profile.name, publisherRole: role,
            publisherContact: store.profile.contact
        )
        if kind == .community {
            animal.updates = [CommunityUpdate(authorName: store.profile.name, text: "建檔：\(haunt)", fed: fedNow)]
        }
        store.addCommunityAnimal(animal, photo: photo)
        dismiss()
    }
}
