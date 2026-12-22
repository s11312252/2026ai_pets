import SwiftUI
import PhotosUI
import MapKit

/// 領養 / 散養動物詳情 + 社區動態（「有什麼新消息嗎？」）
struct CommunityDetailView: View {
    var animalID: UUID

    @Environment(AppStore.self) private var store
    @State private var draft = ""
    @State private var fed = false
    @State private var photoItem: PhotosPickerItem?
    @State private var photo: UIImage?
    @State private var showContact = false

    var body: some View {
        if let animal = store.animal(animalID) {
            content(animal)
        } else {
            ContentUnavailableView("找不到資料", systemImage: "questionmark.circle")
        }
    }

    private func content(_ animal: CommunityAnimal) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                PetPhotoView(photoID: animal.photoID, species: animal.traits.species, colors: animal.traits.colors, cornerRadius: 0)
                    .frame(height: 300)
                    .frame(maxWidth: .infinity)
                    .clipped()

                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text(animal.name).font(.largeTitle.bold())
                        TagLabel(text: animal.kind == .adoption ? "待領養" : "社區散養", color: animal.kind == .adoption ? Theme.orange : Theme.green, filled: true)
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        InfoRow(symbol: "pawprint.fill", title: "品種", value: "\(animal.traits.breed) · \(animal.ageText)")
                        InfoRow(symbol: "heart.fill", title: "個性", value: animal.personality)
                        InfoRow(symbol: "cross.case.fill", title: "結紮", value: animal.neutered ? "已結紮" + (animal.isEarTipped ? "（剪耳）" : "") : "未結紮")
                        InfoRow(symbol: "mappin.circle.fill", title: animal.kind == .adoption ? "地點" : "固定出沒", value: "\(animal.city)\(animal.district) \(animal.haunt)")
                        InfoRow(symbol: "person.fill", title: "發布者", value: "\(animal.publisherName)（\(animal.publisherRole)）")
                    }

                    if animal.kind == .adoption {
                        Button {
                            showContact = true
                        } label: {
                            Label("我想領養", systemImage: "heart.circle.fill").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                    } else {
                        Map(initialPosition: .region(MKCoordinateRegion(center: animal.coordinate.clCoordinate, latitudinalMeters: 800, longitudinalMeters: 800))) {
                            Annotation(animal.name, coordinate: animal.coordinate.clCoordinate) {
                                PetPin(photoID: animal.photoID, species: animal.traits.species, colors: animal.traits.colors, borderColor: Theme.green)
                            }
                        }
                        .frame(height: 150)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                        .allowsHitTesting(false)
                    }

                    Divider()
                    Text("社區動態").font(.headline)
                    composer(animal)
                    ForEach(animal.updates) { update in
                        UpdateRow(update: update)
                    }
                    if animal.updates.isEmpty {
                        Text("還沒有動態").font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal)
            }
            .padding(.bottom, 16)
        }
        .background(Theme.background)
        .navigationTitle(animal.name)
        .navigationBarTitleDisplayMode(.inline)
        .alert("聯絡\(animal.publisherRole)", isPresented: $showContact) {
            Button("好") {}
        } message: {
            Text("\(animal.publisherName)\n\(animal.publisherContact)\n\n領養前請做好長期照顧的準備，並配合結紮、植入晶片與登記。")
        }
        .onChange(of: photoItem) { _, item in
            Task {
                if let data = try? await item?.loadTransferable(type: Data.self) {
                    photo = UIImage(data: data)?.resized(maxDimension: 1600)
                }
            }
        }
    }

    private func composer(_ animal: CommunityAnimal) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "person.crop.circle.fill").font(.title).foregroundStyle(Theme.orange)
                VStack(alignment: .leading, spacing: 6) {
                    Text(store.profile.name).font(.subheadline.bold())
                    TextField("有什麼新消息嗎？", text: $draft, axis: .vertical)
                        .lineLimit(1...4)
                }
            }
            if let photo {
                Image(uiImage: photo).resizable().scaledToFill().frame(height: 140).clipShape(RoundedRectangle(cornerRadius: 10))
            }
            HStack {
                PhotosPicker(selection: $photoItem, matching: .images) {
                    Image(systemName: "photo").font(.title3)
                }
                Toggle(isOn: $fed) {
                    Label("今天有餵食", systemImage: "fork.knife")
                }
                .toggleStyle(.button)
                .controlSize(.small)
                Spacer()
                Button("發佈") {
                    store.addCommunityUpdate(to: animal.id, text: draft, photo: photo, fed: fed)
                    draft = ""
                    fed = false
                    photo = nil
                    photoItem = nil
                }
                .buttonStyle(.borderedProminent)
                .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty && photo == nil)
            }
        }
        .padding(12)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 14))
    }
}

private struct UpdateRow: View {
    var update: CommunityUpdate

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "person.circle.fill").font(.title2).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(update.authorName).font(.subheadline.bold())
                    Text(update.date.relativeText).font(.caption).foregroundStyle(.secondary)
                    if update.fed { TagLabel(text: "已餵食", color: Theme.green, symbol: "fork.knife") }
                }
                if !update.text.isEmpty { Text(update.text).font(.subheadline) }
                if let photoID = update.photoID {
                    PetPhotoView(photoID: photoID, species: .other, cornerRadius: 10)
                        .frame(height: 160)
                        .frame(maxWidth: .infinity)
                        .clipped()
                }
            }
        }
        .padding(.vertical, 4)
    }
}
