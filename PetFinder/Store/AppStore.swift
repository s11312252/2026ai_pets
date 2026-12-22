import SwiftUI
import Observation

enum AppTab: Hashable {
    case lost, map, community, sightings
}

enum Route: Hashable {
    case lostPost(UUID)
    case sighting(UUID)
    case community(UUID)
    case pathForPost(UUID)
    case pathForSightings([UUID])
    case chatList
    case chat(UUID)
    case profile
    case tasks
    case checkIn
    case coins
    case settings
}

@MainActor
@Observable
final class AppRouter {
    var tab: AppTab = .lost
    var showCapture = false
    var isKeyboardVisible = false
    var lostPath = NavigationPath()
    var mapPath = NavigationPath()
    var communityPath = NavigationPath()
    var sightingsPath = NavigationPath()

    func openChat() {
        tab = .lost
        lostPath = NavigationPath()
        lostPath.append(Route.chatList)
    }
}

struct ToastMessage: Identifiable, Equatable {
    let id = UUID()
    var text: String
    var symbol = "checkmark.circle.fill"
}

enum RedeemItem: String, CaseIterable, Identifiable {
    case boost, rewardBoost, vetCoupon, shopCoupon

    var id: String { rawValue }

    var title: String {
        switch self {
        case .boost: "平台協尋置頂券"
        case .rewardBoost: "懸賞金加碼 NT$100"
        case .vetCoupon: "合作寵物醫院 9 折券"
        case .shopCoupon: "寵物用品店 NT$50 折價券"
        }
    }

    var detail: String {
        switch self {
        case .boost: "讓您的協尋文在遺失區置頂 72 小時"
        case .rewardBoost: "把 Coin 轉為懸賞金，提高路人回報意願"
        case .vetCoupon: "限台中市合作院所，結帳出示即可"
        case .shopCoupon: "單筆滿 NT$300 可使用"
        }
    }

    var cost: Int {
        switch self {
        case .boost: 50
        case .rewardBoost: 100
        case .vetCoupon: 80
        case .shopCoupon: 60
        }
    }

    var symbol: String {
        switch self {
        case .boost: "pin.fill"
        case .rewardBoost: "dollarsign.circle.fill"
        case .vetCoupon: "cross.case.fill"
        case .shopCoupon: "bag.fill"
        }
    }

    var needsPost: Bool { self == .boost || self == .rewardBoost }
}

struct SightingSubmission {
    var comparedCount: Int
    var matchedMine: [LostPost]
    var matchedOthers: [LostPost]
}

/// App 的唯一資料來源。目前存在本機 JSON，之後換成 Supabase / Firebase 時，
/// 只需改寫 load / save 與各個動作函式內的寫入，畫面不用動。
@MainActor
@Observable
final class AppStore {
    var lostPosts: [LostPost] = []
    var sightings: [Sighting] = []
    var community: [CommunityAnimal] = []
    var threads: [ChatThread] = []
    var profile: UserProfile
    var filter = SearchFilter()
    var toast: ToastMessage?

    struct Snapshot: Codable {
        var lostPosts: [LostPost]
        var sightings: [Sighting]
        var community: [CommunityAnimal]
        var threads: [ChatThread]
        var profile: UserProfile
    }

    @ObservationIgnored private let fileURL = URL.documentsDirectory.appending(path: "petfinder-data.json")

    init() {
        let snapshot: Snapshot
        if let data = try? Data(contentsOf: fileURL),
           let decoded = try? JSONDecoder().decode(Snapshot.self, from: data) {
            snapshot = decoded
        } else {
            snapshot = SampleData.make()
        }
        profile = snapshot.profile
        apply(snapshot)
    }

    private func apply(_ snapshot: Snapshot) {
        lostPosts = snapshot.lostPosts
        sightings = snapshot.sightings
        community = snapshot.community
        threads = snapshot.threads
        profile = snapshot.profile
    }

    func save() {
        let snapshot = Snapshot(lostPosts: lostPosts, sightings: sightings, community: community, threads: threads, profile: profile)
        do {
            try JSONEncoder().encode(snapshot).write(to: fileURL, options: .atomic)
        } catch {
            print("Save failed: \(error)")
        }
    }

    func resetDemoData() {
        ImageStore.deleteAll()
        apply(SampleData.make())
        filter = SearchFilter()
        save()
        showToast("已重置示範資料", symbol: "arrow.counterclockwise")
    }

    func showToast(_ text: String, symbol: String = "checkmark.circle.fill") {
        toast = ToastMessage(text: text, symbol: symbol)
    }

    // MARK: - 查詢

    func post(_ id: UUID) -> LostPost? { lostPosts.first { $0.id == id } }
    func sighting(_ id: UUID) -> Sighting? { sightings.first { $0.id == id } }
    func animal(_ id: UUID) -> CommunityAnimal? { community.first { $0.id == id } }
    func thread(_ id: UUID) -> ChatThread? { threads.first { $0.id == id } }

    func isMine(_ post: LostPost) -> Bool { post.ownerID == profile.id }
    var myPosts: [LostPost] { lostPosts.filter(isMine).sorted { $0.createdAt > $1.createdAt } }
    var activePosts: [LostPost] { lostPosts.filter { !$0.isFound } }

    var assistantThreadID: UUID {
        if let thread = threads.first(where: { $0.kind == .assistant }) { return thread.id }
        let thread = ChatThread(kind: .assistant, title: "尋回小幫手 AI", subtitle: "24 小時比對目擊回報")
        threads.insert(thread, at: 0)
        return thread.id
    }

    var totalUnread: Int { threads.reduce(0) { $0 + $1.unreadCount } }

    /// 首頁：近 72 小時（或全部）的遺失文，置頂券優先
    func homePosts(showAll: Bool) -> [LostPost] {
        activePosts
            .filter { showAll || $0.hoursSinceLost <= 72 }
            .filter(filter.matches)
            .sorted { ($0.isBoosted ? 1 : 0, $0.lostAt) > ($1.isBoosted ? 1 : 0, $1.lostAt) }
    }

    func mapPosts() -> [LostPost] {
        activePosts.filter(filter.matches)
    }

    func mapSightings() -> [Sighting] {
        sightings.filter { filter.matches($0) }
    }

    func nearbyActivePosts(around coordinate: Coordinate, within meters: Double) -> [LostPost] {
        activePosts.filter { $0.coordinate.distance(to: coordinate) <= meters && $0.hoursSinceLost <= 72 }
    }

    /// 某協尋文的軌跡點：走失地點 + 飼主確認的目擊 + AI 判定相似度 ≥ 75% 的目擊
    func trackPoints(for post: LostPost) -> [TrackPoint] {
        var points = [TrackPoint(
            id: post.id, coordinate: post.coordinate, date: post.lostAt,
            label: "走失地點", isLostPoint: true, isConfirmed: true
        )]
        let linked = sightings.filter { $0.linkedLostPostID == post.id }
        points += linked.map {
            TrackPoint(id: $0.id, coordinate: $0.coordinate, date: $0.seenAt, label: "已確認目擊", isLostPoint: false, isConfirmed: true)
        }
        let candidates = MatchingEngine.candidates(for: post, in: sightings.filter { $0.linkedLostPostID == nil })
        points += candidates.map {
            TrackPoint(
                id: $0.sighting.id, coordinate: $0.sighting.coordinate, date: $0.sighting.seenAt,
                label: "疑似目擊 \(Int($0.result.score * 100))%", isLostPoint: false, isConfirmed: false
            )
        }
        return points.sorted { $0.date < $1.date }
    }

    func trackPoints(forSightings ids: [UUID]) -> [TrackPoint] {
        sightings.filter { ids.contains($0.id) }.map {
            TrackPoint(id: $0.id, coordinate: $0.coordinate, date: $0.seenAt, label: $0.source.rawValue, isLostPoint: false, isConfirmed: false)
        }
        .sorted { $0.date < $1.date }
    }

    // MARK: - 飼主端：發布協尋

    @discardableResult
    func publishLostPost(_ draft: LostPost, images: [UIImage]) async -> Int {
        var post = draft
        post.ownerUID = CloudService.shared.uid
        for image in images {
            guard let id = ImageStore.save(image) else { continue }
            post.photoIDs.append(id)
            CloudService.shared.uploadPhoto(id: id, image: image)
        }
        if let first = images.first {
            post.featurePrint = await PetAI.featurePrint(for: first)
        }
        lostPosts.insert(post, at: 0)
        CloudService.shared.save(post)

        appendAI("感謝您的發文，AI 正在為您查看有無「\(post.petName)」的目擊回報 🔍")
        let candidates = MatchingEngine.candidates(for: post, in: sightings).prefix(3)
        if candidates.isEmpty {
            appendAI("""
            很抱歉，目前資料庫尚未有相符的萌寵目擊報告。我們已將此特徵加入即時監控，如有進一步消息會立刻通知您。
            建議您也可前往「路人拍的全部走失寵物區」手動翻閱，或查看爬蟲匯整的外部資訊。
            """)
        } else {
            appendAI("感謝您的發文，AI 為您直擊疑似您的寵物！以下 \(candidates.count) 筆目擊相似度超過 75%，請協助確認：")
            for candidate in candidates {
                appendMatchCard(post: post, sighting: candidate.sighting, result: candidate.result)
            }
            NotificationService.shared.notify(
                title: "AI 為您直擊疑似「\(post.petName)」！",
                body: "找到 \(candidates.count) 筆相似度超過 75% 的目擊回報，請盡快確認。"
            )
        }
        save()
        return candidates.count
    }

    func markFound(_ postID: UUID) {
        guard let index = lostPosts.firstIndex(where: { $0.id == postID }) else { return }
        lostPosts[index].isFound = true
        CloudService.shared.save(lostPosts[index])
        save()
        showToast("恭喜「\(lostPosts[index].petName)」回家了！🎉", symbol: "house.fill")
    }

    func toggleFavorite(_ postID: UUID) {
        if profile.favoritePostIDs.contains(postID) {
            profile.favoritePostIDs.remove(postID)
        } else {
            profile.favoritePostIDs.insert(postID)
        }
        save()
    }

    // MARK: - 路人端：隨手拍回報

    func submitSighting(_ draft: Sighting, photo: UIImage?) -> SightingSubmission {
        var sighting = draft
        sighting.reporterUID = CloudService.shared.uid
        if let photo, let id = ImageStore.save(photo) {
            sighting.photoID = id
            CloudService.shared.uploadPhoto(id: id, image: photo)
        }
        sightings.insert(sighting, at: 0)
        CloudService.shared.save(sighting)

        let candidates = MatchingEngine.candidates(for: sighting, in: activePosts)
        var mine: [LostPost] = []
        var others: [LostPost] = []
        for candidate in candidates.prefix(3) {
            if isMine(candidate.post) {
                mine.append(candidate.post)
                notifyOwner(post: candidate.post, sighting: sighting, result: candidate.result)
            } else {
                others.append(candidate.post)
            }
        }

        var thanks = "感謝您的熱心幫走失動物找回家的路，下次也麻煩您了！"
        if !others.isEmpty {
            thanks += "\nAI 比對到 \(others.count) 則相似的協尋文（\(others.map(\.petName).joined(separator: "、"))），已主動通知飼主。若飼主確認是牠，您將獲得 \(Rewards.confirmedSightingCoins) Coin 與 \(Rewards.confirmedSightingExp) 經驗值。"
        }
        appendAI(thanks)
        advanceTask(.photoAnimal)
        save()
        return SightingSubmission(comparedCount: activePosts.count, matchedMine: mine, matchedOthers: others)
    }

    // MARK: - AI 助理配對確認

    func decide(messageID: UUID, threadID: UUID, decision: MatchDecision) {
        guard let t = threads.firstIndex(where: { $0.id == threadID }),
              let m = threads[t].messages.firstIndex(where: { $0.id == messageID }),
              let card = threads[t].messages[m].match
        else { return }
        threads[t].messages[m].match?.decision = decision

        switch decision {
        case .confirmed:
            confirm(sightingID: card.sightingID, postID: card.lostPostID)
        case .rejected:
            appendAI("收到！已將這筆目擊排除。AI 會持續監控新的目擊回報，有消息會立刻通知您。")
            save()
        case .pending:
            break
        }
    }

    /// 飼主確認「是，這是我的寵物」：連結線索、解鎖回報者聯絡方式、給回報者獎勵
    func confirm(sightingID: UUID, postID: UUID) {
        guard let s = sightings.firstIndex(where: { $0.id == sightingID }), let post = post(postID) else { return }
        sightings[s].linkedLostPostID = postID
        CloudService.shared.link(sightingID: sightingID, to: postID)
        let sighting = sightings[s]

        if sighting.source.isCrawler {
            appendAI("太好了！這筆線索來自「\(sighting.source.rawValue)」（爬蟲匯整），請依原文聯絡發文者：\(sighting.reporterContact)。已將這個目擊點加入「\(post.petName)」的路徑分析。")
        } else if sighting.reporterID == profile.id {
            // 自己拍、自己確認（單機示範時常見），不需要開聊天室給自己
            appendAI("太好了！這筆目擊是您自己回報的，已將這個目擊點加入「\(post.petName)」的路徑分析。")
        } else {
            appendAI("太好了！已為您解鎖回報者的聯絡方式：\(sighting.reporterName)（\(sighting.reporterContact)）。您可以在訊息區直接聯繫，或使用匿名通話。已將這個目擊點加入「\(post.petName)」的路徑分析。")
            openPersonThread(
                name: sighting.reporterName, contact: sighting.reporterContact,
                firstMessage: "您已與回報者 \(sighting.reporterName) 建立聯繫（協尋：\(post.petName)）。"
            )
        }

        if sighting.reporterID == profile.id {
            profile.confirmedReports += 1
            reward(coins: Rewards.confirmedSightingCoins, exp: Rewards.confirmedSightingExp, reason: "有效目擊回報")
        }
        save()
        showToast("已確認目擊並加入路徑分析", symbol: "map.fill")
    }

    // MARK: - 聊天

    private func appendAI(_ text: String, match: MatchCard? = nil) {
        let id = assistantThreadID
        guard let index = threads.firstIndex(where: { $0.id == id }) else { return }
        threads[index].messages.append(ChatMessage(sender: .ai, text: text, match: match))
        threads[index].unreadCount += 1
    }

    /// AI 助理推播配對卡片 + 系統通知給飼主（本機回報或其他手機的回報都走這裡）
    private func notifyOwner(post: LostPost, sighting: Sighting, result: MatchResult) {
        appendAI("AI 為您直擊疑似您的寵物「\(post.petName)」！有路人剛剛回報了目擊照片：")
        appendMatchCard(post: post, sighting: sighting, result: result)
        NotificationService.shared.notify(
            title: "AI 為您直擊疑似「\(post.petName)」！",
            body: "\(sighting.address) 有新的目擊回報，相似度 \(Int(result.score * 100))%。"
        )
    }

    private func appendMatchCard(post: LostPost, sighting: Sighting, result: MatchResult) {
        let card = MatchCard(lostPostID: post.id, sightingID: sighting.id, score: result.score, imageScore: result.imageScore)
        appendAI(result.reasons.joined(separator: " · "), match: card)
    }

    @discardableResult
    func openPersonThread(name: String, contact: String, firstMessage: String) -> UUID {
        if let existing = threads.first(where: { $0.kind == .person && $0.title == name }) {
            return existing.id
        }
        var thread = ChatThread(kind: .person, title: name, subtitle: "目擊回報者", peerContact: contact)
        thread.messages.append(ChatMessage(sender: .system, text: firstMessage))
        thread.unreadCount = 1
        threads.append(thread)
        return thread.id
    }

    func markRead(_ threadID: UUID) {
        guard let index = threads.firstIndex(where: { $0.id == threadID }), threads[index].unreadCount > 0 else { return }
        threads[index].unreadCount = 0
        save()
    }

    func send(_ text: String, to threadID: UUID) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let index = threads.firstIndex(where: { $0.id == threadID }) else { return }
        threads[index].messages.append(ChatMessage(sender: .me, text: trimmed))
        save()
        guard threads[index].kind == .assistant else { return }

        let reply = AssistantReplies.reply(to: trimmed, store: self)
        Task {
            try? await Task.sleep(for: .milliseconds(700))
            guard let i = threads.firstIndex(where: { $0.id == threadID }) else { return }
            threads[i].messages.append(ChatMessage(sender: .ai, text: reply))
            save()
        }
    }

    // MARK: - 任務 / 獎勵

    func taskKey(_ task: DailyTask, on date: Date = .now) -> String { "\(date.dayKey)|\(task.rawValue)" }

    func progress(of task: DailyTask) -> Int { profile.taskProgress[taskKey(task)] ?? 0 }
    func isClaimed(_ task: DailyTask) -> Bool { profile.claimedTasks.contains(taskKey(task)) }
    func isComplete(_ task: DailyTask) -> Bool { progress(of: task) >= task.goal }

    func advanceTask(_ task: DailyTask, by amount: Int = 1) {
        let key = taskKey(task)
        let before = profile.taskProgress[key] ?? 0
        guard before < task.goal else { return }
        profile.taskProgress[key] = min(task.goal, before + amount)
        save()
    }

    func claim(_ task: DailyTask) {
        guard isComplete(task), !isClaimed(task) else { return }
        profile.claimedTasks.insert(taskKey(task))
        reward(coins: task.coinReward, exp: task.expReward, reason: task.title)
        save()
    }

    var checkedInToday: Bool { profile.checkIns.contains(Date.now.dayKey) }

    var checkInStreak: Int {
        var streak = 0
        var day = Date.now
        if !checkedInToday { day = Calendar.current.date(byAdding: .day, value: -1, to: day)! }
        while profile.checkIns.contains(day.dayKey) {
            streak += 1
            day = Calendar.current.date(byAdding: .day, value: -1, to: day)!
        }
        return streak
    }

    func checkIn() {
        guard !checkedInToday else { return }
        profile.checkIns.insert(Date.now.dayKey)
        advanceTask(.checkIn)
        save()
        syncProfile()
        showToast("簽到成功！連續 \(checkInStreak) 天", symbol: "pawprint.fill")
    }

    func recordView(of postID: UUID) {
        let key = Date.now.dayKey
        var viewed = profile.viewedPosts[key] ?? []
        guard !viewed.contains(postID) else { return }
        viewed.append(postID)
        // 只保留今天的紀錄
        profile.viewedPosts = [key: viewed]
        advanceTask(.patrol)
    }

    private func reward(coins: Int, exp: Int, reason: String) {
        let oldLevel = profile.level
        profile.coins += coins
        profile.exp += exp
        syncProfile()
        if profile.level > oldLevel {
            showToast("升級到 Level \(profile.level)！動保榮譽值提升 🎖️", symbol: "star.fill")
        } else {
            showToast("\(reason)：+\(coins) Coin、+\(exp) 經驗值", symbol: "dollarsign.circle.fill")
        }
    }

    // MARK: - Coin 兌換

    func redeem(_ item: RedeemItem, postID: UUID? = nil) -> Bool {
        guard profile.coins >= item.cost else { return false }
        switch item {
        case .boost:
            guard let postID, let i = lostPosts.firstIndex(where: { $0.id == postID }) else { return false }
            lostPosts[i].isBoosted = true
            CloudService.shared.save(lostPosts[i])
        case .rewardBoost:
            guard let postID, let i = lostPosts.firstIndex(where: { $0.id == postID }) else { return false }
            lostPosts[i].reward += 100
            CloudService.shared.save(lostPosts[i])
        case .vetCoupon, .shopCoupon:
            let code = String(UUID().uuidString.prefix(8))
            profile.coupons.append("\(item.title)｜\(code)")
        }
        profile.coins -= item.cost
        save()
        syncProfile()
        showToast("已兌換「\(item.title)」", symbol: item.symbol)
        return true
    }

    // MARK: - 個人資料

    func updateProfile(name: String, city: String, age: Int, contact: String) {
        profile.name = name
        profile.city = city
        profile.age = age
        profile.contact = contact
        save()
        syncProfile()
    }

    private func syncProfile() {
        CloudService.shared.saveProfile(profile)
    }

    // MARK: - 浪浪領養 / 散養

    func addCommunityAnimal(_ animal: CommunityAnimal, photo: UIImage?) {
        var animal = animal
        animal.publisherUID = CloudService.shared.uid
        if let photo, let id = ImageStore.save(photo) {
            animal.photoID = id
            CloudService.shared.uploadPhoto(id: id, image: photo)
        }
        community.insert(animal, at: 0)
        CloudService.shared.save(animal)
        save()
        showToast("已發布到「\(animal.kind.rawValue)」", symbol: "pawprint.fill")
    }

    func addCommunityUpdate(to animalID: UUID, text: String, photo: UIImage?, fed: Bool) {
        guard let index = community.firstIndex(where: { $0.id == animalID }) else { return }
        var photoID: String?
        if let photo, let id = ImageStore.save(photo) {
            photoID = id
            CloudService.shared.uploadPhoto(id: id, image: photo)
        }
        let update = CommunityUpdate(authorName: profile.name, text: text, photoID: photoID, fed: fed)
        community[index].updates.insert(update, at: 0)
        CloudService.shared.append(update, to: animalID)
        save()
    }

    // MARK: - 雲端同步（Firebase）

    /// 登入 Firebase 後：用帳號 UID 當使用者 ID，雲端有資料就用雲端的
    func adoptCloudUser(uid: String, email: String, name: String?, remoteProfile: UserProfile?) {
        let id = UUID(firebaseUID: uid)
        if var remote = remoteProfile {
            remote.id = id
            profile = remote
        } else {
            profile.id = id
            let fallback = String(email.split(separator: "@").first ?? "")
            profile.name = (name?.isEmpty == false ? name : nil) ?? fallback
            profile.contact = email
        }
        save()
    }

    func applyRemote(lostPosts remote: [LostPost]) {
        lostPosts = remote.sorted { $0.createdAt > $1.createdAt }
        save()
    }

    func applyRemote(community remote: [CommunityAnimal]) {
        community = remote
            .map { animal in
                var animal = animal
                animal.updates.sort { $0.date > $1.date }
                return animal
            }
            .sorted { $0.lastSeenAt > $1.lastSeenAt }
        save()
    }

    /// - newFromOthers：其他使用者剛上傳的目擊，拿來比對我的協尋文
    func applyRemote(sightings remote: [Sighting], newFromOthers fresh: [Sighting]) {
        let linkedBefore = Dictionary(sightings.map { ($0.id, $0.linkedLostPostID) }, uniquingKeysWith: { first, _ in first })
        sightings = remote.sorted { $0.seenAt > $1.seenAt }

        // 我回報的目擊，被別的飼主在他的手機上確認了 → 有效目擊回報獎勵
        for sighting in sightings where sighting.reporterID == profile.id {
            guard let postID = sighting.linkedLostPostID, let wasLinked = linkedBefore[sighting.id], wasLinked == nil,
                  let post = post(postID), !isMine(post) else { continue }
            profile.confirmedReports += 1
            appendAI("好消息！「\(post.petName)」的飼主確認了您的目擊回報 🎉 謝謝您幫牠找到回家的路。")
            reward(coins: Rewards.confirmedSightingCoins, exp: Rewards.confirmedSightingExp, reason: "有效目擊回報")
        }

        // 其他人的新目擊 → 比對我的協尋文，達 75% 推播給我
        let mine = activePosts.filter(isMine)
        for sighting in fresh {
            for candidate in MatchingEngine.candidates(for: sighting, in: mine).prefix(3) {
                notifyOwner(post: candidate.post, sighting: sighting, result: candidate.result)
            }
        }
        save()
    }
}

extension Date {
    var dayKey: String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: self)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}
