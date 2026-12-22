import Foundation
import UIKit
import CryptoKit
import Observation
import FirebaseCore
import FirebaseAuth
import FirebaseFirestore
import FirebaseStorage

enum CloudConfig {
    /// 有 GoogleService-Info.plist 才啟用 Firebase；沒有就維持本機示範模式
    static var hasConfigFile: Bool {
        Bundle.main.url(forResource: "GoogleService-Info", withExtension: "plist") != nil
    }

    /// Cloud Storage 需要 Blaze 付費方案。經費確定前，照片縮小後存在 Firestore 的 photos 集合（免費額度內）；
    /// 升級方案後改成 true，照片就會改傳到 Storage。
    static let usesCloudStorage = false
}

/// Firebase：Auth（信箱登入）、Firestore（協尋文、目擊、領養散養、使用者資料、照片）
///
/// Firestore 集合：
///   users/{uid}               使用者資料（暱稱、地區、Coin、經驗值…）
///   lostPosts/{id}            協尋文
///   sightings/{id}            目擊回報
///   communityAnimals/{id}     待領養 / 社區散養
///   photos/{photoID}          照片（JPEG，Storage 啟用前使用）
@MainActor
@Observable
final class CloudService {
    static let shared = CloudService()

    private(set) var isConfigured = false
    private(set) var uid: String?
    private(set) var email: String?
    /// 第一次收到登入狀態前為 false，避免登入畫面閃一下
    private(set) var hasResolvedAuth = false
    private(set) var lastError: String?

    var isSignedIn: Bool { uid != nil }
    var isActive: Bool { isConfigured && isSignedIn }

    @ObservationIgnored private weak var store: AppStore?
    @ObservationIgnored private var listeners: [ListenerRegistration] = []
    @ObservationIgnored private var authHandle: AuthStateDidChangeListenerHandle?
    /// nil 代表還沒收到第一次快照（第一次載入的舊資料不算「新目擊」）
    @ObservationIgnored private var knownSightingIDs: Set<UUID>?
    @ObservationIgnored private var photoTasks: [String: Task<UIImage?, Never>] = [:]
    /// 註冊時先記住暱稱：登入狀態的通知可能比「寫入暱稱」更早到
    @ObservationIgnored private var pendingDisplayName: String?

    private var db: Firestore { Firestore.firestore() }

    // MARK: - 啟動

    func configure(store: AppStore) {
        self.store = store
        guard CloudConfig.hasConfigFile else {
            hasResolvedAuth = true
            return
        }
        if FirebaseApp.app() == nil { FirebaseApp.configure() }
        isConfigured = true
        authHandle = Auth.auth().addStateDidChangeListener { [weak self] _, user in
            let uid = user?.uid
            let email = user?.email
            let name = user?.displayName
            Task { @MainActor in await self?.authChanged(uid: uid, email: email, name: name) }
        }
    }

    private func authChanged(uid: String?, email: String?, name: String?) async {
        let changed = uid != self.uid
        self.uid = uid
        self.email = email
        hasResolvedAuth = true
        guard changed else { return }
        stopListening()
        guard let uid, let store else { return }

        // 讀雲端的使用者資料；第一次登入就用本機資料建立
        let displayName = pendingDisplayName ?? name
        pendingDisplayName = nil
        if let remote = try? await db.collection("users").document(uid).getDocument(as: UserProfile.self) {
            store.adoptCloudUser(uid: uid, email: email ?? "", name: displayName, remoteProfile: remote)
        } else {
            store.adoptCloudUser(uid: uid, email: email ?? "", name: displayName, remoteProfile: nil)
            saveProfile(store.profile)
        }
        startListening()
    }

    // MARK: - 帳號

    func signUp(name: String, email: String, password: String) async throws {
        pendingDisplayName = name
        do {
            let result = try await Auth.auth().createUser(withEmail: email, password: password)
            let change = result.user.createProfileChangeRequest()
            change.displayName = name
            try await change.commitChanges()
        } catch {
            pendingDisplayName = nil
            throw error
        }
    }

    func signIn(email: String, password: String) async throws {
        _ = try await Auth.auth().signIn(withEmail: email, password: password)
    }

    func sendPasswordReset(email: String) async throws {
        try await Auth.auth().sendPasswordReset(withEmail: email)
    }

    func signOut() {
        try? Auth.auth().signOut()
    }

    static func message(for error: Error) -> String {
        let nsError = error as NSError
        guard nsError.domain == AuthErrorDomain, let code = AuthErrorCode(rawValue: nsError.code) else {
            return error.localizedDescription
        }
        switch code {
        case .emailAlreadyInUse: return "這個信箱已經註冊過了，請直接登入"
        case .invalidEmail: return "信箱格式不正確"
        case .weakPassword: return "密碼太短，至少要 6 個字元"
        case .wrongPassword, .invalidCredential, .userNotFound: return "信箱或密碼錯誤"
        case .networkError: return "網路連線失敗，請稍後再試"
        case .tooManyRequests: return "嘗試太多次了，請稍後再試"
        default: return error.localizedDescription
        }
    }

    // MARK: - 寫入

    func save(_ post: LostPost) { write("lostPosts", id: post.id, post) }
    func save(_ sighting: Sighting) { write("sightings", id: sighting.id, sighting) }
    func save(_ animal: CommunityAnimal) { write("communityAnimals", id: animal.id, animal) }

    func saveProfile(_ profile: UserProfile) {
        guard isActive, let uid else { return }
        do {
            try db.collection("users").document(uid).setData(from: profile) { [weak self] error in
                Task { @MainActor in self?.report(error) }
            }
        } catch {
            report(error)
        }
    }

    /// 飼主確認配對：只改 linkedLostPostID 一個欄位（安全規則只允許這樣改別人的目擊）
    func link(sightingID: UUID, to postID: UUID) {
        guard isActive else { return }
        db.collection("sightings").document(sightingID.uuidString)
            .updateData(["linkedLostPostID": postID.uuidString]) { [weak self] error in
                Task { @MainActor in self?.report(error) }
            }
    }

    /// 社區動態：只往 updates 陣列加一筆（任何登入者都能回報餵食、出沒）
    func append(_ update: CommunityUpdate, to animalID: UUID) {
        guard isActive else { return }
        do {
            let encoded = try Firestore.Encoder().encode(update)
            db.collection("communityAnimals").document(animalID.uuidString)
                .updateData(["updates": FieldValue.arrayUnion([encoded])]) { [weak self] error in
                    Task { @MainActor in self?.report(error) }
                }
        } catch {
            report(error)
        }
    }

    private func write<T: Encodable>(_ collection: String, id: UUID, _ value: T) {
        guard isActive else { return }
        do {
            try db.collection(collection).document(id.uuidString).setData(from: value) { [weak self] error in
                Task { @MainActor in self?.report(error) }
            }
        } catch {
            report(error)
        }
    }

    private func report(_ error: Error?) {
        guard let error else { return }
        lastError = error.localizedDescription
        print("Firebase error: \(error)")
        store?.showToast("雲端同步失敗：\(error.localizedDescription)", symbol: "exclamationmark.icloud")
    }

    // MARK: - 照片

    func uploadPhoto(id: String, image: UIImage) {
        guard isActive, let uid else { return }
        if CloudConfig.usesCloudStorage {
            guard let data = image.resized(maxDimension: 1600).jpegData(compressionQuality: 0.8) else { return }
            let metadata = StorageMetadata()
            metadata.contentType = "image/jpeg"
            Storage.storage().reference(withPath: "photos/\(id).jpg").putData(data, metadata: metadata) { [weak self] _, error in
                Task { @MainActor in self?.report(error) }
            }
        } else {
            // Firestore 單筆文件上限 1 MiB，縮到 960px、品質 0.6 約 80~200 KB
            guard let data = image.resized(maxDimension: 960).jpegData(compressionQuality: 0.6) else { return }
            db.collection("photos").document(id).setData([
                "jpeg": data,
                "ownerUID": uid,
                "createdAt": FieldValue.serverTimestamp(),
            ]) { [weak self] error in
                Task { @MainActor in self?.report(error) }
            }
        }
    }

    /// 下載別人上傳的照片，存進本機快取
    func fetchPhoto(id: String) async -> UIImage? {
        guard isActive else { return nil }
        if let running = photoTasks[id] { return await running.value }
        let task = Task<UIImage?, Never> { [db] in
            let data: Data?
            if CloudConfig.usesCloudStorage {
                data = try? await Storage.storage().reference(withPath: "photos/\(id).jpg").data(maxSize: 10 * 1024 * 1024)
            } else {
                data = try? await db.collection("photos").document(id).getDocument().get("jpeg") as? Data
            }
            guard let data, let image = UIImage(data: data) else { return nil }
            ImageStore.save(image, id: id)
            return image
        }
        photoTasks[id] = task
        let image = await task.value
        photoTasks[id] = nil
        return image
    }

    // MARK: - 即時同步

    private func startListening() {
        listeners.append(db.collection("lostPosts").addSnapshotListener { [weak self] snapshot, error in
            let posts = snapshot?.documents.compactMap { try? $0.data(as: LostPost.self) }
            Task { @MainActor in
                self?.report(error)
                if let posts { self?.store?.applyRemote(lostPosts: posts) }
            }
        })
        listeners.append(db.collection("sightings").addSnapshotListener { [weak self] snapshot, error in
            let sightings = snapshot?.documents.compactMap { try? $0.data(as: Sighting.self) }
            Task { @MainActor in
                self?.report(error)
                if let sightings { self?.receive(sightings) }
            }
        })
        listeners.append(db.collection("communityAnimals").addSnapshotListener { [weak self] snapshot, error in
            let animals = snapshot?.documents.compactMap { try? $0.data(as: CommunityAnimal.self) }
            Task { @MainActor in
                self?.report(error)
                if let animals { self?.store?.applyRemote(community: animals) }
            }
        })
    }

    private func receive(_ sightings: [Sighting]) {
        let ids = Set(sightings.map(\.id))
        var fresh: [Sighting] = []
        if let known = knownSightingIDs {
            fresh = sightings.filter { !known.contains($0.id) && $0.reporterUID != uid }
        }
        knownSightingIDs = ids
        store?.applyRemote(sightings: sightings, newFromOthers: fresh)
    }

    private func stopListening() {
        listeners.forEach { $0.remove() }
        listeners.removeAll()
        knownSightingIDs = nil
    }

    // MARK: - 示範資料

    /// 把 App 內建的示範資料上傳到 Firestore（資料庫還是空的時候方便展示）
    func uploadSampleData() async throws -> Int {
        guard isActive, let uid else { return 0 }
        let sample = SampleData.make()
        let batch = db.batch()
        for var post in sample.lostPosts {
            post.ownerUID = uid
            try batch.setData(from: post, forDocument: db.collection("lostPosts").document(post.id.uuidString))
        }
        for var sighting in sample.sightings {
            sighting.reporterUID = uid
            try batch.setData(from: sighting, forDocument: db.collection("sightings").document(sighting.id.uuidString))
        }
        for var animal in sample.community {
            animal.publisherUID = uid
            try batch.setData(from: animal, forDocument: db.collection("communityAnimals").document(animal.id.uuidString))
        }
        try await batch.commit()
        return sample.lostPosts.count + sample.sightings.count + sample.community.count
    }
}

extension UUID {
    /// 把 Firebase UID 轉成固定的 UUID，讓 ownerID / reporterID 等既有欄位沿用
    init(firebaseUID: String) {
        var b = Array(SHA256.hash(data: Data(firebaseUID.utf8)).prefix(16))
        b[6] = (b[6] & 0x0F) | 0x50
        b[8] = (b[8] & 0x3F) | 0x80
        self = UUID(uuid: (b[0], b[1], b[2], b[3], b[4], b[5], b[6], b[7], b[8], b[9], b[10], b[11], b[12], b[13], b[14], b[15]))
    }
}
