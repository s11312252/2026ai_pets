import Foundation

enum Taiwan {
    static let cities = [
        "臺北市", "新北市", "基隆市", "桃園市", "新竹市", "新竹縣",
        "苗栗縣", "臺中市", "彰化縣", "南投縣", "雲林縣", "嘉義市",
        "嘉義縣", "臺南市", "高雄市", "屏東縣", "宜蘭縣", "花蓮縣",
        "臺東縣", "澎湖縣", "金門縣", "連江縣",
    ]

    /// 篩選頁第一排先顯示的常用縣市，其餘按「展開」
    static let featuredCities = ["臺北市", "新北市", "桃園市", "臺中市", "臺南市", "高雄市"]

    /// 「台」「臺」統一，方便比對地理編碼回傳的縣市名稱
    static func normalize(_ name: String) -> String {
        name.replacingOccurrences(of: "台", with: "臺")
    }

    static func matchCity(_ raw: String) -> String? {
        let normalized = normalize(raw)
        return cities.first { normalized.contains($0) }
    }
}

enum TimeWindow: String, CaseIterable, Identifiable {
    case h24 = "24H 內"
    case d3 = "3 天內"
    case w1 = "1 週內"
    case all = "不限"

    var id: String { rawValue }

    var interval: TimeInterval? {
        switch self {
        case .h24: 24 * 3600
        case .d3: 3 * 24 * 3600
        case .w1: 7 * 24 * 3600
        case .all: nil
        }
    }
}

/// 二階段篩選條件 — 首頁列表、地圖與「路人拍的全部」共用同一份，做到即時連動
struct SearchFilter: Equatable {
    // 第一階段：常用核心項
    var keyword = ""
    var cities: Set<String> = []
    var species: Set<Species> = []
    var timeWindow: TimeWindow = .all
    // 第二階段：深度特徵
    var collar: CollarStatus?
    var colors: Set<FurColor> = []
    var marks: Set<SpecialMark> = []

    var isActive: Bool { self != SearchFilter() }

    var activeCount: Int {
        var count = 0
        if !keyword.isEmpty { count += 1 }
        if !cities.isEmpty { count += 1 }
        if !species.isEmpty { count += 1 }
        if timeWindow != .all { count += 1 }
        if collar != nil { count += 1 }
        if !colors.isEmpty { count += 1 }
        if !marks.isEmpty { count += 1 }
        return count
    }

    func matches(traits: PetTraits, city: String, date: Date, searchableText: String, ignoreSpecies: Bool = false) -> Bool {
        if !cities.isEmpty && !cities.contains(Taiwan.normalize(city)) { return false }
        if !ignoreSpecies && !species.isEmpty && !species.contains(traits.species) { return false }
        if let interval = timeWindow.interval, Date().timeIntervalSince(date) > interval { return false }
        if let collar, traits.collar != collar { return false }
        if !colors.isEmpty && colors.isDisjoint(with: traits.colors) { return false }
        if !marks.isEmpty && !marks.isSubset(of: traits.marks) { return false }
        let trimmed = keyword.trimmingCharacters(in: .whitespaces)
        if !trimmed.isEmpty {
            let haystack = Taiwan.normalize(searchableText).lowercased()
            let needles = Taiwan.normalize(trimmed).lowercased().split(separator: " ")
            if !needles.allSatisfy({ haystack.contains($0) }) { return false }
        }
        return true
    }

    func matches(_ post: LostPost) -> Bool {
        matches(
            traits: post.traits, city: post.city, date: post.lostAt,
            searchableText: [post.petName, post.traits.breed, post.city, post.address, post.featuresText, post.traits.colorText].joined(separator: " ")
        )
    }

    func matches(_ sighting: Sighting, ignoreSpecies: Bool = false) -> Bool {
        matches(
            traits: sighting.traits, city: sighting.city, date: sighting.seenAt,
            searchableText: [sighting.traits.breed, sighting.city, sighting.address, sighting.note, sighting.traits.colorText].joined(separator: " "),
            ignoreSpecies: ignoreSpecies
        )
    }
}
