import Foundation

struct MatchResult: Hashable {
    var score: Double
    var imageScore: Double?
    var traitScore: Double
    var reasons: [String]

    static let none = MatchResult(score: 0, imageScore: nil, traitScore: 0, reasons: [])

    var isMatch: Bool { score >= MatchingEngine.threshold }
}

/// 雙端比對：協尋文（飼主）↔ 目擊回報（路人 / 爬蟲）。
/// 結構化特徵 = 毛色 35% + 項圈 10% + 剪耳 10% + 距離 25% + 時間 20%（物種不同直接 0 分）
/// 綜合分數 = 影像相似度 40% + 結構化特徵 60%；沒有照片時只用結構化特徵。
/// 影像相似度 = YOLOv8 去背後兩張照片的 ResNet50 特徵向量餘弦相似度（見 PetAI）。
/// ResNet50 是 ImageNet 通用特徵、沒有針對「同一隻寵物」訓練（12/22 去背實測：同一隻平均約 73%、不同隻約 26%，外觀很像的同品種仍可能高達 72%），
/// 所以影像只佔 40%；換成專門訓練的寵物辨識模型後可以提高影像權重。
/// 達到 75% 門檻即觸發 AI 助理主動推播（規格書設定值）。
enum MatchingEngine {
    static let threshold = 0.75

    static func evaluate(lost: LostPost, sighting: Sighting) -> MatchResult {
        guard lost.traits.species == sighting.traits.species else { return .none }
        var reasons: [String] = []

        // 時間：走失前 2 小時以前的目擊不可能是牠
        let hours = sighting.seenAt.timeIntervalSince(lost.lostAt) / 3600
        let timeScore: Double
        if hours < -2 {
            return .none
        } else if hours <= 72 {
            timeScore = 1
            reasons.append(hours < 1 ? "走失後不久目擊" : "走失後 \(Int(hours)) 小時目擊")
        } else {
            timeScore = max(0, 1 - (hours - 72) / (24 * 11))
        }

        // 距離：貓活動半徑小、狗大
        let km = lost.coordinate.distance(to: sighting.coordinate) / 1000
        let maxKm: Double = switch lost.traits.species {
        case .dog: 15
        case .cat: 5
        case .other: 3
        }
        let distanceScore = km <= 1 ? 1 : max(0, 1 - (km - 1) / (maxKm - 1))
        if distanceScore > 0.5 { reasons.append(String(format: "距離 %.1f 公里", km)) }

        let colorScore = FurColor.similarity(lost.traits.colors, sighting.traits.colors)
        if colorScore >= 0.99 { reasons.append("毛色相符") }

        // 項圈可能會掉，所以不同時不給 0
        let collarScore: Double
        if lost.traits.collar == .unknown || sighting.traits.collar == .unknown {
            collarScore = 0.6
        } else if lost.traits.collar == sighting.traits.collar {
            collarScore = 1
            if lost.traits.collar == .yes { reasons.append("都有項圈") }
        } else {
            collarScore = 0.15
        }

        // 剪耳是永久特徵；受傷、穿衣服會變動，不列入
        let earTipMatch = lost.traits.marks.contains(.earTipped) == sighting.traits.marks.contains(.earTipped)
        let markScore = earTipMatch ? 1.0 : 0.2
        if earTipMatch && lost.traits.marks.contains(.earTipped) { reasons.append("都有剪耳") }

        var traitScore = 0.35 * colorScore + 0.10 * collarScore + 0.10 * markScore + 0.25 * distanceScore + 0.20 * timeScore
        // 毛色明顯不同時，就算時間地點很近也不該配對（例如三花貓 vs 白灰布偶貓）
        if !lost.traits.colors.isEmpty && !sighting.traits.colors.isEmpty && colorScore < 0.5 {
            traitScore *= 0.8
        }

        var imageScore: Double?
        if let a = lost.featurePrint, let b = sighting.featurePrint {
            imageScore = PetAI.similarity(a, b)
        }

        let score: Double
        if let imageScore {
            score = 0.40 * imageScore + 0.60 * traitScore
            reasons.insert("影像相似度 \(Int(imageScore * 100))%", at: 0)
        } else {
            score = traitScore
        }
        return MatchResult(score: score, imageScore: imageScore, traitScore: traitScore, reasons: reasons)
    }

    static func candidates(for lost: LostPost, in sightings: [Sighting]) -> [(sighting: Sighting, result: MatchResult)] {
        sightings
            .filter { $0.linkedLostPostID == nil || $0.linkedLostPostID == lost.id }
            .map { ($0, evaluate(lost: lost, sighting: $0)) }
            .filter { $0.1.isMatch }
            .sorted { $0.1.score > $1.1.score }
    }

    static func candidates(for sighting: Sighting, in posts: [LostPost]) -> [(post: LostPost, result: MatchResult)] {
        posts
            .filter { !$0.isFound }
            .map { ($0, evaluate(lost: $0, sighting: sighting)) }
            .filter { $0.1.isMatch }
            .sorted { $0.1.score > $1.1.score }
    }
}
