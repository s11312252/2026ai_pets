#if DEBUG
import SwiftUI

/// 只在 Debug 建置有效：用啟動參數直接打開某個畫面、登入測試帳號、跑自動測試，方便截圖或驗證。
///
///     xcrun simctl launch booted com.lostpetfinder.ios -demoTab map
///     xcrun simctl launch booted com.lostpetfinder.ios -demoRoute path
///     xcrun simctl launch booted com.lostpetfinder.ios -demoReset YES -demoFlow match
///     xcrun simctl launch booted com.lostpetfinder.ios -demoLogin tester1@lostpetfinder.test -demoPassword 密碼 -demoFlow post
///
/// demoTab：lost / map / community / sightings
/// demoRoute：post / path / chats / assistant / profile / tasks / checkin / coins / settings / sighting / animal / capture
/// demoLogin + demoPassword：（有接 Firebase 時）先登入這個帳號
/// demoSeed YES：（登入後）把示範資料上傳到 Firestore
/// demoFlow：用 App 的 Documents/test_lost.jpg、test_sighting.jpg 自動測試
///     post  ＝ 以目前帳號發布協尋文「小黑」
///     sight ＝ 以目前帳號回報一筆目擊
///     match ＝ 兩個都做（單機測試）
///     ai    ＝ 只跑 YOLOv8 去背 + ResNet50 比對兩張測試照片（並存下去背影像），不寫入任何資料
/// demoConfirm YES：match 之後自動按下「是，這是我的寵物」
@MainActor
enum DebugLaunch {
    static func apply(store: AppStore, router: AppRouter) async {
        let defaults = UserDefaults.standard
        if defaults.bool(forKey: "demoReset") { store.resetDemoData() }

        if let email = defaults.string(forKey: "demoLogin"), let password = defaults.string(forKey: "demoPassword") {
            guard await signIn(email: email, password: password, store: store) else { return }
        }
        if defaults.bool(forKey: "demoSeed") {
            do {
                log("已上傳示範資料 \(try await CloudService.shared.uploadSampleData()) 筆")
            } catch {
                log("上傳示範資料失敗：\(error.localizedDescription)")
            }
        }

        switch defaults.string(forKey: "demoTab") {
        case "map": router.tab = .map
        case "community": router.tab = .community
        case "sightings": router.tab = .sightings
        default: break
        }

        switch defaults.string(forKey: "demoFlow") {
        case "match": await runMatchFlow(store: store, router: router)
        case "ai": await runAITest()
        case "post": await publishTestPost(store: store); openChat(store: store, router: router)
        case "sight": await submitTestSighting(store: store); openChat(store: store, router: router)
        default: break
        }

        guard let route = defaults.string(forKey: "demoRoute") else { return }
        let mimi = store.lostPosts.first { $0.petName == "咪咪" }
        let target: Route? = switch route {
        case "post": mimi.map { .lostPost($0.id) }
        case "path": mimi.map { .pathForPost($0.id) }
        case "chats": .chatList
        case "assistant": .chat(store.assistantThreadID)
        case "profile": .profile
        case "tasks": .tasks
        case "checkin": .checkIn
        case "coins": .coins
        case "settings": .settings
        case "sighting": store.sightings.first { $0.photoID != nil }.map { .sighting($0.id) } ?? store.sightings.first.map { .sighting($0.id) }
        case "animal": store.community.first { $0.kind == .community }.map { .community($0.id) }
        default: nil
        }
        if route == "capture" { router.showCapture = true }
        if let target { append(target, router: router) }
    }

    // MARK: - Firebase 測試帳號登入

    private static func signIn(email: String, password: String, store: AppStore) async -> Bool {
        let cloud = CloudService.shared
        guard cloud.isConfigured else {
            log("沒有 GoogleService-Info.plist，略過登入")
            return true
        }
        await waitUntil { cloud.hasResolvedAuth }
        if cloud.email?.lowercased() != email.lowercased() {
            if cloud.isSignedIn {
                cloud.signOut()
                await waitUntil { !cloud.isSignedIn }
            }
            do {
                try await cloud.signIn(email: email, password: password)
            } catch {
                log("登入失敗：\(CloudService.message(for: error))")
                return false
            }
        }
        // 等登入完成、使用者資料載入、第一次雲端資料同步進來
        await waitUntil { cloud.isActive && store.profile.id == UUID(firebaseUID: cloud.uid ?? "") }
        try? await Task.sleep(for: .seconds(2))
        log("已登入 \(email)（\(store.profile.name)），雲端資料：協尋 \(store.lostPosts.count)、目擊 \(store.sightings.count)、散養領養 \(store.community.count)")
        return true
    }

    private static func waitUntil(timeout: Double = 15, _ condition: () -> Bool) async {
        let deadline = Date.now.addingTimeInterval(timeout)
        while !condition() && Date.now < deadline {
            try? await Task.sleep(for: .milliseconds(100))
        }
    }

    // MARK: - 工具

    /// 印在主控台，同時寫進 Documents/debug_log.txt（方便從模擬器容器讀取）
    private static func log(_ message: String) {
        print("[DebugLaunch] \(message)")
        let url = URL.documentsDirectory.appending(path: "debug_log.txt")
        let line = Data((message + "\n").utf8)
        if let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile()
            handle.write(line)
            try? handle.close()
        } else {
            try? line.write(to: url)
        }
    }

    private static func append(_ route: Route, router: AppRouter) {
        switch router.tab {
        case .lost: router.lostPath.append(route)
        case .map: router.mapPath.append(route)
        case .community: router.communityPath.append(route)
        case .sightings: router.sightingsPath.append(route)
        }
    }

    private static func openChat(store: AppStore, router: AppRouter) {
        router.tab = .lost
        router.lostPath.append(Route.chat(store.assistantThreadID))
    }

    private static func testImage(_ name: String) -> UIImage? {
        let image = UIImage(contentsOfFile: URL.documentsDirectory.appending(path: name).path)
        if image == nil { log("找不到 Documents/\(name)") }
        return image
    }

    // MARK: - 測試流程

    /// 飼主端：發布協尋文「小黑」
    @discardableResult
    private static func publishTestPost(store: AppStore) async -> LostPost? {
        guard let image = testImage("test_lost.jpg") else { return nil }
        let analysis = await PetAI.analyze(image)
        log("協尋照片 AI：\(analysis.summary)")
        let draft = LostPost(
            ownerID: store.profile.id, ownerName: store.profile.name, ownerContact: store.profile.contact,
            petName: "小黑", gender: .male, ageText: "2歲",
            traits: PetTraits(species: analysis.species ?? .cat, breed: "米克斯", colors: analysis.colors),
            featuresText: "黃眼睛、短毛", ownerMessage: "（自動測試）", lostAt: .now.addingTimeInterval(-2 * 3600),
            city: "臺中市", address: "臺中市西區美村路一段", coordinate: Coordinate(latitude: 24.1500, longitude: 120.6650), reward: 1000
        )
        await store.publishLostPost(draft, images: [image])
        let post = store.myPosts.first { $0.petName == "小黑" }
        log("已發布協尋文「小黑」\(post.map { "（\($0.id.uuidString.prefix(8))）" } ?? "")")
        return post
    }

    /// 路人端：隨手拍回報（加浮水印、AI 分析）
    @discardableResult
    private static func submitTestSighting(store: AppStore) async -> Sighting? {
        guard let image = testImage("test_sighting.jpg") else { return nil }
        let analysis = await PetAI.analyze(image)
        log("目擊照片 AI：\(analysis.summary)")
        let seenAt = Date()
        let place = Coordinate(latitude: 24.1512, longitude: 120.6668)
        let deviceID = Watermark.deviceID
        let code = Watermark.verificationCode(date: seenAt, coordinate: place, deviceID: deviceID)
        let stamped = Watermark.apply(to: image, date: seenAt, coordinate: place, deviceID: deviceID, code: code)
        let sighting = Sighting(
            reporterID: store.profile.id, reporterName: store.profile.name, reporterContact: store.profile.contact,
            traits: PetTraits(species: analysis.species ?? .cat, colors: analysis.colors),
            note: "黑貓趴在地上，脖子圍黃色領巾", seenAt: seenAt, city: "臺中市", address: "臺中市西區美村路一段 120 巷",
            coordinate: place, deviceID: deviceID, verificationCode: code, featurePrint: analysis.featurePrint
        )
        let result = store.submitSighting(sighting, photo: stamped)
        log("已回報目擊：比對 \(result.comparedCount) 則，我的 \(result.matchedMine.map(\.petName))、別人的 \(result.matchedOthers.map(\.petName))")
        return store.sighting(sighting.id)
    }

    /// 只驗證 AI：兩張測試照片各自的 YOLOv8 偵測結果，以及 ResNet50 影像相似度（可與 Mac 上的 compare.py 對照）
    private static func runAITest() async {
        guard let first = testImage("test_lost.jpg"), let second = testImage("test_sighting.jpg") else { return }
        let start = Date()
        let a = await PetAI.analyze(first)
        let b = await PetAI.analyze(second)
        log("test_lost：\(a.summary)，方框 \(a.boundingBox.map { String(describing: $0) } ?? "無")")
        log("test_sighting：\(b.summary)，方框 \(b.boundingBox.map { String(describing: $0) } ?? "無")")
        // 存下 App 去背後送進 ResNet50 的影像，方便和 Python 的 output/crops 對照
        for (name, analysis) in [("lost", a), ("sighting", b)] {
            if let subject = analysis.subjectImage, let data = UIImage(cgImage: subject).jpegData(compressionQuality: 0.9) {
                try? data.write(to: URL.documentsDirectory.appending(path: "debug_subject_\(name).jpg"))
            }
        }
        if let x = a.featurePrint, let y = b.featurePrint, let score = PetAI.similarity(x, y) {
            log(String(format: "ResNet50 影像相似度 %.2f%%（兩張共花 %.1f 秒）", score * 100, Date().timeIntervalSince(start)))
        } else {
            log("無法計算影像相似度")
        }
    }

    /// 單機：發協尋 → 回報目擊 →（選擇性）確認配對
    private static func runMatchFlow(store: AppStore, router: AppRouter) async {
        guard await publishTestPost(store: store) != nil, let sighting = await submitTestSighting(store: store) else { return }

        if let post = store.myPosts.first(where: { $0.petName == "小黑" }) {
            let match = MatchingEngine.evaluate(lost: post, sighting: sighting)
            log(String(
                format: "綜合 %.2f、影像 %@、特徵 %.2f → %@",
                match.score, match.imageScore.map { String(format: "%.2f", $0) } ?? "無", match.traitScore,
                match.isMatch ? "推播給飼主" : "未達 75%"
            ))
        }

        if UserDefaults.standard.bool(forKey: "demoConfirm"),
           let thread = store.thread(store.assistantThreadID),
           let card = thread.messages.last(where: { $0.match?.decision == .pending }) {
            let coinsBefore = store.profile.coins
            store.decide(messageID: card.id, threadID: thread.id, decision: .confirmed)
            let linked = store.sighting(sighting.id)?.linkedLostPostID != nil
            log("確認配對：目擊已連結 \(linked)、Coin \(coinsBefore) → \(store.profile.coins)、對話數 \(store.threads.count)")
        }
        openChat(store: store, router: router)
    }
}
#endif
