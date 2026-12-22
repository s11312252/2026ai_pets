import Foundation
import CoreLocation

// MARK: - 基本列舉

enum Species: String, Codable, CaseIterable, Identifiable {
    case dog = "狗"
    case cat = "貓"
    case other = "其他"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .dog: "dog.fill"
        case .cat: "cat.fill"
        case .other: "bird.fill"
        }
    }

    /// 路徑推算時使用的習性描述（規格書：貓傾向沿牆根、狗傾向沿大路）
    var habitDescription: String {
        switch self {
        case .cat: "貓咪受驚後傾向沿牆根移動、躲在車底與暗處，活動半徑小"
        case .dog: "狗狗傾向沿大馬路移動，移動速度快、範圍較大"
        case .other: "小型動物多半就近躲藏，移動距離短"
        }
    }
}

enum FurColor: String, Codable, CaseIterable, Identifiable {
    case black = "黑"
    case white = "白"
    case orange = "橘/黃"
    case gray = "灰"
    case brown = "棕"
    case tuxedo = "賓士"
    case tabby = "虎斑"
    case calico = "三花"
    case tortoiseshell = "玳瑁"
    case other = "其他"

    var id: String { rawValue }

    /// 視覺上相近的毛色（例如賓士貓也帶有黑色），比對時給部分分數
    private var relatives: Set<FurColor> {
        switch self {
        case .black: [.tuxedo, .tortoiseshell]
        case .white: [.tuxedo, .calico]
        case .orange: [.tabby, .calico, .brown]
        case .gray: [.tabby]
        case .brown: [.tabby, .orange, .tortoiseshell]
        case .tuxedo: [.black, .white]
        case .tabby: [.gray, .brown, .orange]
        case .calico: [.tortoiseshell, .orange, .white]
        case .tortoiseshell: [.calico, .black, .brown]
        case .other: []
        }
    }

    /// 兩組毛色的相似度（0...1）。任一方沒有填毛色時回傳偏低的中性分數。
    static func similarity(_ a: Set<FurColor>, _ b: Set<FurColor>) -> Double {
        guard !a.isEmpty, !b.isEmpty else { return 0.3 }
        var total = 0.0
        for color in a {
            if b.contains(color) {
                total += 1
            } else if !color.relatives.isDisjoint(with: b) {
                total += 0.5
            }
        }
        return total / Double(max(a.count, b.count))
    }
}

enum CollarStatus: String, Codable, CaseIterable, Identifiable {
    case yes = "有"
    case no = "無"
    case unknown = "不確定"
    var id: String { rawValue }
}

enum SpecialMark: String, Codable, CaseIterable, Identifiable {
    case earTipped = "剪耳"
    case injured = "受傷"
    case clothes = "有穿衣服"
    var id: String { rawValue }
}

enum Gender: String, Codable, CaseIterable, Identifiable {
    case male = "公"
    case female = "母"
    case unknown = "不明"
    var id: String { rawValue }
}

/// AI 特徵提取後的結構化特徵（品種、毛色、項圈、特殊標記）
struct PetTraits: Codable, Hashable {
    var species: Species
    var breed: String = ""
    var colors: Set<FurColor> = []
    var collar: CollarStatus = .unknown
    var marks: Set<SpecialMark> = []

    var colorText: String {
        colors.isEmpty ? "未填" : FurColor.allCases.filter(colors.contains).map(\.rawValue).joined(separator: "、")
    }
}

// MARK: - 座標

struct Coordinate: Codable, Hashable {
    var latitude: Double
    var longitude: Double

    init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }

    init(_ coordinate: CLLocationCoordinate2D) {
        self.init(latitude: coordinate.latitude, longitude: coordinate.longitude)
    }

    var clCoordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    /// 兩點距離（公尺）
    func distance(to other: Coordinate) -> CLLocationDistance {
        CLLocation(latitude: latitude, longitude: longitude)
            .distance(from: CLLocation(latitude: other.latitude, longitude: other.longitude))
    }

    var shortText: String {
        String(format: "%.5f, %.5f", latitude, longitude)
    }

    /// 台中市北區崇德路二段附近，作為無 GPS 時的預設位置
    static let taichung = Coordinate(latitude: 24.1650, longitude: 120.6850)

    var isInTaiwan: Bool {
        (21.8...26.5).contains(latitude) && (118.0...122.1).contains(longitude)
    }
}

// MARK: - 遺失協尋文（飼主端）

struct LostPost: Identifiable, Codable, Hashable {
    var id = UUID()
    var ownerID: UUID
    var ownerName: String
    var ownerContact: String
    var petName: String
    var gender: Gender
    var ageText: String
    var traits: PetTraits
    var featuresText: String
    var ownerMessage: String
    var lostAt: Date
    var city: String
    var address: String
    var coordinate: Coordinate
    var reward: Int
    var photoIDs: [String] = []
    var createdAt = Date()
    var isFound = false
    var isBoosted = false
    /// ResNet50 影像特徵向量（2048 個 Float32，見 PetAI）
    var featurePrint: Data?
    /// Firebase 登入帳號的 UID（雲端模式才有，安全規則用它判斷誰能修改）
    var ownerUID: String?

    var title: String {
        let breed = traits.breed.isEmpty ? "\(traits.species.rawValue)" : traits.breed
        return "\(breed)-\(petName)"
    }

    var subtitle: String {
        [gender.rawValue, ageText, city].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    var hoursSinceLost: Double { Date().timeIntervalSince(lostAt) / 3600 }
    var isWithinGolden24h: Bool { hoursSinceLost < 24 }
}

// MARK: - 目擊回報（路人端 / 爬蟲）

enum SightingSource: String, Codable, CaseIterable {
    case app = "路人隨手拍"
    case facebook = "FB 地方社團"
    case ptt = "PTT"
    case dcard = "Dcard"
    case threads = "Threads"
    case government = "政府協尋網"

    var isCrawler: Bool { self != .app }
}

enum SightingKind: String, Codable, CaseIterable, Identifiable {
    case suspectedLost = "疑似走失"
    case stray = "街頭流浪"
    case injured = "受傷需救援"
    var id: String { rawValue }
}

struct Sighting: Identifiable, Codable, Hashable {
    var id = UUID()
    var reporterID: UUID
    var reporterName: String
    var reporterContact: String
    var source: SightingSource = .app
    var kind: SightingKind = .suspectedLost
    var traits: PetTraits
    var note: String
    var seenAt: Date
    var city: String
    var address: String
    var coordinate: Coordinate
    var photoID: String?
    var deviceID: String
    /// 浮水印上的防偽驗證碼（時間 + GPS + 裝置 ID 的雜湊）
    var verificationCode: String
    /// 飼主按下「是，這是我的寵物」後連結的協尋文
    var linkedLostPostID: UUID?
    var featurePrint: Data?
    /// Firebase 登入帳號的 UID（雲端模式才有）
    var reporterUID: String?
}

// MARK: - 浪浪領養 / 社區散養

enum CommunityKind: String, Codable, CaseIterable, Identifiable {
    case adoption = "待領養名單"
    case community = "社區散養/街貓"
    var id: String { rawValue }
}

struct CommunityUpdate: Identifiable, Codable, Hashable {
    var id = UUID()
    var authorName: String
    var text: String
    var date = Date()
    var photoID: String?
    var fed = false
}

struct CommunityAnimal: Identifiable, Codable, Hashable {
    var id = UUID()
    var kind: CommunityKind
    var name: String
    var traits: PetTraits
    var ageText: String
    var personality: String
    var neutered: Bool
    var city: String
    var district: String
    /// 固定出沒點（散養）或送養地點
    var haunt: String
    var coordinate: Coordinate
    var photoID: String?
    var publisherName: String
    var publisherRole: String
    var publisherContact: String
    var createdAt = Date()
    var updates: [CommunityUpdate] = []
    /// Firebase 登入帳號的 UID（雲端模式才有）
    var publisherUID: String?

    var isEarTipped: Bool { traits.marks.contains(.earTipped) }
    var lastFedAt: Date? { updates.filter(\.fed).map(\.date).max() }
    var lastSeenAt: Date { updates.map(\.date).max() ?? createdAt }
}

// MARK: - 聊天 / AI 助理

enum ChatSender: String, Codable {
    case ai, me, other, system
}

enum MatchDecision: String, Codable {
    case pending, confirmed, rejected
}

/// AI 助理推播的配對卡片
struct MatchCard: Codable, Hashable {
    var lostPostID: UUID
    var sightingID: UUID
    var score: Double
    var imageScore: Double?
    var decision: MatchDecision = .pending
}

struct ChatMessage: Identifiable, Codable, Hashable {
    var id = UUID()
    var sender: ChatSender
    var text: String
    var date = Date()
    var match: MatchCard?
}

enum ThreadKind: String, Codable {
    case assistant, person
}

struct ChatThread: Identifiable, Codable, Hashable {
    var id = UUID()
    var kind: ThreadKind
    var title: String
    var subtitle: String = ""
    var peerContact: String?
    var messages: [ChatMessage] = []
    var unreadCount = 0

    var lastMessage: ChatMessage? { messages.last }
}

// MARK: - 使用者 / 任務

struct UserProfile: Codable {
    var id: UUID
    var name: String
    var city: String
    var age: Int
    var contact: String
    var exp: Int
    var coins: Int
    /// 簽到日期（yyyy-MM-dd）
    var checkIns: Set<String> = []
    /// 每日任務進度，key = "yyyy-MM-dd|taskID"
    var taskProgress: [String: Int] = [:]
    /// 已領取的每日任務，key = "yyyy-MM-dd|taskID"
    var claimedTasks: Set<String> = []
    /// 今日已瀏覽的協尋文（愛心巡查任務用）
    var viewedPosts: [String: [UUID]] = [:]
    var favoritePostIDs: Set<UUID> = []
    var coupons: [String] = []
    var confirmedReports = 0

    static let expPerLevel = 100
    var level: Int { exp / Self.expPerLevel + 1 }
    var levelProgress: Double { Double(exp % Self.expPerLevel) / Double(Self.expPerLevel) }
}

enum DailyTask: String, CaseIterable, Identifiable, Codable {
    case checkIn
    case readTip
    case photoAnimal
    case patrol
    case hotspot

    var id: String { rawValue }

    var title: String {
        switch self {
        case .checkIn: "每日登入"
        case .readTip: "閱讀動保小知識"
        case .photoAnimal: "拍一隻動物"
        case .patrol: "愛心巡查"
        case .hotspot: "愛心巡邏熱區走訪"
        }
    }

    var detail: String {
        switch self {
        case .checkIn: "每天打開 App 簽到一次"
        case .readTip: "讀一則動物保護小知識"
        case .photoAnimal: "用 App 相機回報一次目擊"
        case .patrol: "今天查看 3 則遺失貼文並閱讀完整資訊"
        case .hotspot: "打開地圖查看附近的走失熱點"
        }
    }

    var symbol: String {
        switch self {
        case .checkIn: "calendar.badge.checkmark"
        case .readTip: "book.fill"
        case .photoAnimal: "camera.fill"
        case .patrol: "eye.fill"
        case .hotspot: "map.fill"
        }
    }

    var goal: Int { self == .patrol ? 3 : 1 }

    /// 規格書：降低任務獎勵權重，避免路人為刷代幣而濫拍
    var coinReward: Int {
        switch self {
        case .checkIn, .readTip, .hotspot: 2
        case .photoAnimal, .patrol: 5
        }
    }

    var expReward: Int {
        switch self {
        case .checkIn, .readTip: 2
        case .hotspot, .patrol: 5
        case .photoAnimal: 10
        }
    }
}

/// 有效目擊回報（經飼主確認）的獎勵 — 遠高於每日任務
enum Rewards {
    static let confirmedSightingCoins = 50
    static let confirmedSightingExp = 100
}
