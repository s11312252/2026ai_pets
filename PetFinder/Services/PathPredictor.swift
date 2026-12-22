import Foundation
import CoreLocation
import MapKit

struct TrackPoint: Identifiable, Hashable {
    var id: UUID
    var coordinate: Coordinate
    var date: Date
    var label: String
    var isLostPoint: Bool
    var isConfirmed: Bool
}

struct PathArrow: Identifiable, Hashable {
    let id = UUID()
    var coordinate: CLLocationCoordinate2D
    /// 方位角（度，北 = 0，順時針）
    var bearing: Double

    static func == (lhs: PathArrow, rhs: PathArrow) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

struct PathPrediction {
    var points: [TrackPoint]
    /// 已觀測的軌跡（依時間排序、平滑後）
    var observed: [CLLocationCoordinate2D]
    /// 推算出的「可擬路徑」
    var predicted: [CLLocationCoordinate2D]
    var searchCenter: CLLocationCoordinate2D
    var searchRadius: CLLocationDistance
    var arrows: [PathArrow]
    var headingText: String?
    var speedKmh: Double?
    var summary: String
}

/// 地圖動態路徑渲染演算法（Map Path Rendering）：
/// 1. 同一隻動物在不同時間 tᵢ、不同 GPS 座標 pᵢ 的目擊點依時間排序
/// 2. 以 Catmull-Rom 曲線平滑串接（漸層色代表時間新舊）
/// 3. 以最近幾段的加權速度向量做運動學外插，並依物種習性限制速度
///    （貓沿牆根、移動慢且會躲藏；狗沿大路、移動快）
/// 4. 依「距離最後目擊經過的時間」擴大建議搜尋半徑
enum PathPredictor {
    static func predict(points rawPoints: [TrackPoint], species: Species, petName: String, now: Date = .now) -> PathPrediction? {
        let points = rawPoints.sorted { $0.date < $1.date }
        guard let last = points.last else { return nil }

        let hoursSinceLast = max(0, now.timeIntervalSince(last.date) / 3600)
        let habit = Habit.of(species)
        let radius = min(habit.maxRadius, habit.baseRadius + habit.radiusGrowthPerHour * hoursSinceLast)

        let coordinates = points.map(\.coordinate.clCoordinate)
        let observed = coordinates.count >= 3 ? catmullRom(coordinates, samplesPerSegment: 12) : coordinates

        var arrows: [PathArrow] = []
        for (a, b) in zip(coordinates, coordinates.dropFirst()) where distance(a, b) > 15 {
            arrows.append(PathArrow(coordinate: midpoint(a, b), bearing: bearing(from: a, to: b)))
        }

        guard points.count >= 2 else {
            let summary = "目前只有 1 個目擊點，無法判斷移動方向。\(species.habitDescription)，建議以最後位置為中心搜尋 \(Int(radius)) 公尺內。"
            return PathPrediction(
                points: points, observed: observed, predicted: [], searchCenter: last.coordinate.clCoordinate,
                searchRadius: radius, arrows: arrows, headingText: nil, speedKmh: nil, summary: summary
            )
        }

        // 最近 3 段的速度向量，越新的權重越高（公尺 / 小時，東為 x、北為 y）
        var weightedX = 0.0, weightedY = 0.0, totalWeight = 0.0
        let segments = Array(zip(points, points.dropFirst())).suffix(3)
        for (index, (a, b)) in segments.enumerated() {
            let hours = max(0.25, b.date.timeIntervalSince(a.date) / 3600)
            let (dx, dy) = offsetMeters(from: a.coordinate.clCoordinate, to: b.coordinate.clCoordinate)
            let weight = Double(index + 1)
            weightedX += dx / hours * weight
            weightedY += dy / hours * weight
            totalWeight += weight
        }
        var vx = weightedX / totalWeight
        var vy = weightedY / totalWeight
        var speed = hypot(vx, vy)
        if speed > habit.maxSpeed {
            vx *= habit.maxSpeed / speed
            vy *= habit.maxSpeed / speed
            speed = habit.maxSpeed
        }

        // 外插：最多推算 6 小時，貓會逐漸躲起來所以打折
        let horizon = min(6, max(1, hoursSinceLast))
        let travel = horizon * habit.persistence
        let lastCoordinate = last.coordinate.clCoordinate
        var predicted: [CLLocationCoordinate2D] = [lastCoordinate]
        let steps = 8
        for step in 1...steps {
            let t = travel * Double(step) / Double(steps)
            // 狗沿大路：方向穩定；貓沿牆根：路徑較曲折，加一點左右擺動
            let wiggle = habit.wiggle * sin(Double(step) * 1.3) * speed * 0.15
            let px = vx * t + (-vy / max(speed, 0.001)) * wiggle
            let py = vy * t + (vx / max(speed, 0.001)) * wiggle
            predicted.append(offset(lastCoordinate, eastMeters: px, northMeters: py))
        }
        let center = predicted.last ?? lastCoordinate
        if let beforeEnd = predicted.dropLast().last, distance(beforeEnd, center) > 5 {
            arrows.append(PathArrow(coordinate: center, bearing: bearing(from: beforeEnd, to: center)))
        }

        let heading = compassText(bearing(from: points.first!.coordinate.clCoordinate, to: lastCoordinate))
        let speedKmh = speed / 1000
        let summary = """
        依 \(points.count) 個目擊點推算，\(petName) 整體往\(heading)方向移動，平均約 \(String(format: "%.2f", speedKmh)) 公里/小時。\
        \(species.habitDescription)。距離最後目擊已 \(hoursText(hoursSinceLast))，建議優先搜尋虛線終點周邊 \(Int(radius)) 公尺內。
        """
        return PathPrediction(
            points: points, observed: observed, predicted: predicted, searchCenter: center,
            searchRadius: radius, arrows: arrows, headingText: heading, speedKmh: speedKmh, summary: summary
        )
    }

    /// 進階：把路徑吸附到實際道路（Apple 地圖步行路線）。狗沿大路移動時效果最明顯。
    static func roadSnapped(_ coordinates: [CLLocationCoordinate2D]) async -> [CLLocationCoordinate2D]? {
        guard coordinates.count >= 2 else { return nil }
        var result: [CLLocationCoordinate2D] = []
        for (a, b) in zip(coordinates, coordinates.dropFirst()) {
            let request = MKDirections.Request()
            request.source = MKMapItem(placemark: MKPlacemark(coordinate: a))
            request.destination = MKMapItem(placemark: MKPlacemark(coordinate: b))
            request.transportType = .walking
            guard let route = try? await MKDirections(request: request).calculate().routes.first else { return nil }
            let polyline = route.polyline
            var buffer = [CLLocationCoordinate2D](repeating: kCLLocationCoordinate2DInvalid, count: polyline.pointCount)
            polyline.getCoordinates(&buffer, range: NSRange(location: 0, length: polyline.pointCount))
            result.append(contentsOf: buffer)
        }
        return result
    }

    // MARK: - 習性參數

    private struct Habit {
        var maxSpeed: Double          // 公尺 / 小時
        var persistence: Double       // 外插打折（貓會躲起來）
        var wiggle: Double            // 路徑擺動程度
        var baseRadius: Double
        var radiusGrowthPerHour: Double
        var maxRadius: Double

        static func of(_ species: Species) -> Habit {
            switch species {
            case .cat:
                Habit(maxSpeed: 300, persistence: 0.6, wiggle: 1, baseRadius: 200, radiusGrowthPerHour: 40, maxRadius: 1000)
            case .dog:
                Habit(maxSpeed: 1500, persistence: 1, wiggle: 0.2, baseRadius: 400, radiusGrowthPerHour: 250, maxRadius: 5000)
            case .other:
                Habit(maxSpeed: 200, persistence: 0.5, wiggle: 0.6, baseRadius: 150, radiusGrowthPerHour: 30, maxRadius: 800)
            }
        }
    }

    // MARK: - 幾何工具

    private static let metersPerDegreeLat = 110_574.0

    private static func metersPerDegreeLon(_ latitude: Double) -> Double {
        111_320 * cos(latitude * .pi / 180)
    }

    private static func offsetMeters(from a: CLLocationCoordinate2D, to b: CLLocationCoordinate2D) -> (Double, Double) {
        ((b.longitude - a.longitude) * metersPerDegreeLon(a.latitude), (b.latitude - a.latitude) * metersPerDegreeLat)
    }

    private static func offset(_ c: CLLocationCoordinate2D, eastMeters: Double, northMeters: Double) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(
            latitude: c.latitude + northMeters / metersPerDegreeLat,
            longitude: c.longitude + eastMeters / metersPerDegreeLon(c.latitude)
        )
    }

    static func distance(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> Double {
        Coordinate(a).distance(to: Coordinate(b))
    }

    private static func midpoint(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: (a.latitude + b.latitude) / 2, longitude: (a.longitude + b.longitude) / 2)
    }

    static func bearing(from a: CLLocationCoordinate2D, to b: CLLocationCoordinate2D) -> Double {
        let (dx, dy) = offsetMeters(from: a, to: b)
        let degrees = atan2(dx, dy) * 180 / .pi
        return degrees < 0 ? degrees + 360 : degrees
    }

    static func compassText(_ bearing: Double) -> String {
        let names = ["北", "東北", "東", "東南", "南", "西南", "西", "西北"]
        return names[Int((bearing + 22.5) / 45) % 8]
    }

    private static func hoursText(_ hours: Double) -> String {
        hours < 1 ? "不到 1 小時" : "\(Int(hours)) 小時"
    }

    /// Catmull-Rom 曲線：讓折線變成平滑、穿過每個目擊點的曲線
    private static func catmullRom(_ points: [CLLocationCoordinate2D], samplesPerSegment: Int) -> [CLLocationCoordinate2D] {
        guard points.count >= 3 else { return points }
        var result: [CLLocationCoordinate2D] = []
        for i in 0..<(points.count - 1) {
            let p0 = points[max(i - 1, 0)]
            let p1 = points[i]
            let p2 = points[i + 1]
            let p3 = points[min(i + 2, points.count - 1)]
            for s in 0..<samplesPerSegment {
                let t = Double(s) / Double(samplesPerSegment)
                let t2 = t * t, t3 = t2 * t
                func blend(_ a: Double, _ b: Double, _ c: Double, _ d: Double) -> Double {
                    0.5 * ((2 * b) + (-a + c) * t + (2 * a - 5 * b + 4 * c - d) * t2 + (-a + 3 * b - 3 * c + d) * t3)
                }
                result.append(CLLocationCoordinate2D(
                    latitude: blend(p0.latitude, p1.latitude, p2.latitude, p3.latitude),
                    longitude: blend(p0.longitude, p1.longitude, p2.longitude, p3.longitude)
                ))
            }
        }
        result.append(points[points.count - 1])
        return result
    }
}

/// 防雜亂聚合機制：同一區域多人重複拍到同一隻動物時，地圖上只顯示一個錨點（最新位置 + 數量），
/// 但保留所有線索，讓飼主點進去可以逐筆比對。
struct SightingCluster: Identifiable {
    var id: UUID { latest.id }
    var sightings: [Sighting]
    var latest: Sighting { sightings.max { $0.seenAt < $1.seenAt }! }
    var count: Int { sightings.count }
    var linkedLostPostID: UUID? { sightings.compactMap(\.linkedLostPostID).first }
}

enum TrackAggregator {
    static let mergeDistance: CLLocationDistance = 600
    static let mergeHours: Double = 48

    static func clusters(from sightings: [Sighting]) -> [SightingCluster] {
        var clusters: [SightingCluster] = []
        // 已被飼主確認的線索直接依協尋文分組
        let linked = Dictionary(grouping: sightings.filter { $0.linkedLostPostID != nil }, by: { $0.linkedLostPostID! })
        clusters += linked.values.map { SightingCluster(sightings: $0) }

        // 其餘依時間序貪婪合併：同物種、毛色有交集、距離與時間都很接近
        for sighting in sightings.filter({ $0.linkedLostPostID == nil }).sorted(by: { $0.seenAt < $1.seenAt }) {
            if let index = clusters.firstIndex(where: { cluster in
                let latest = cluster.latest
                return cluster.linkedLostPostID == nil
                    && latest.traits.species == sighting.traits.species
                    && FurColor.similarity(latest.traits.colors, sighting.traits.colors) >= 0.5
                    && latest.coordinate.distance(to: sighting.coordinate) <= mergeDistance
                    && sighting.seenAt.timeIntervalSince(latest.seenAt) / 3600 <= mergeHours
            }) {
                clusters[index].sightings.append(sighting)
            } else {
                clusters.append(SightingCluster(sightings: [sighting]))
            }
        }
        return clusters
    }
}
