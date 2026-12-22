import SwiftUI
import MapKit

/// 路徑分析：依目擊點的時間順序與物種習性，畫出「可擬路徑（動態移動線條）」與建議搜尋範圍
struct PathAnalysisView: View {
    enum Source: Hashable {
        case post(UUID)
        case sightings([UUID])
    }

    var source: Source

    @Environment(AppStore.self) private var store
    @State private var position: MapCameraPosition = .automatic
    @State private var snapToRoads = false
    @State private var snapped: [CLLocationCoordinate2D]?
    @State private var isSnapping = false
    @State private var progress = 0.0
    @State private var prediction: PathPrediction?
    @State private var isLoaded = false

    var body: some View {
        Group {
            if let prediction {
                content(prediction)
            } else if isLoaded {
                ContentUnavailableView("沒有足夠的目擊資料", systemImage: "point.topleft.down.to.point.bottomright.curvepath")
            } else {
                ProgressView("AI 推算路徑中…")
            }
        }
        .task(id: store.sightings.count) {
            prediction = computePrediction()
            isLoaded = true
        }
    }

    /// 只在進入畫面或線索變動時計算一次（比對與推算都不便宜）
    private func computePrediction() -> PathPrediction? {
        switch source {
        case .post(let id):
            guard let post = store.post(id) else { return nil }
            return PathPredictor.predict(points: store.trackPoints(for: post), species: post.traits.species, petName: post.petName)
        case .sightings(let ids):
            guard let first = ids.first.flatMap(store.sighting) else { return nil }
            return PathPredictor.predict(
                points: store.trackPoints(forSightings: ids), species: first.traits.species,
                petName: "這隻\(first.traits.species.rawValue)"
            )
        }
    }

    private func content(_ prediction: PathPrediction) -> some View {
        let observed = snapped ?? prediction.observed
        let fullPath = observed + prediction.predicted.dropFirst()

        return VStack(spacing: 0) {
            Map(position: $position) {
                MapCircle(center: prediction.searchCenter, radius: prediction.searchRadius)
                    .foregroundStyle(Theme.orange.opacity(0.12))
                    .stroke(Theme.orange.opacity(0.7), style: StrokeStyle(lineWidth: 1.5, dash: [4, 4]))

                if observed.count > 1 {
                    // 漸層色代表時間新舊：淺黃（舊）→ 紅（新）
                    MapPolyline(coordinates: observed)
                        .stroke(
                            Gradient(colors: [Theme.sightingYellow, Theme.orange, Theme.lostRed]),
                            style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round)
                        )
                }
                if prediction.predicted.count > 1 {
                    MapPolyline(coordinates: prediction.predicted)
                        .stroke(Theme.lostRed.opacity(0.8), style: StrokeStyle(lineWidth: 4, lineCap: .round, dash: [6, 8]))
                }

                ForEach(prediction.arrows) { arrow in
                    Annotation("", coordinate: arrow.coordinate, anchor: .center) {
                        Image(systemName: "location.north.fill")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white)
                            .rotationEffect(.degrees(arrow.bearing))
                            .padding(5)
                            .background(Circle().fill(Theme.lostRed))
                    }
                }

                ForEach(Array(prediction.points.enumerated()), id: \.element.id) { index, point in
                    Annotation(point.isLostPoint ? "走失" : point.date.relativeText, coordinate: point.coordinate.clCoordinate) {
                        ZStack {
                            Circle()
                                .fill(point.isLostPoint ? Theme.lostRed : (point.isConfirmed ? Theme.orange : Theme.sightingYellow))
                                .frame(width: 26, height: 26)
                            Text(point.isLostPoint ? "失" : "\(index)")
                                .font(.caption.bold())
                                .foregroundStyle(.white)
                        }
                        .overlay(Circle().stroke(.white, lineWidth: 2))
                    }
                }

                if fullPath.count > 1 {
                    Annotation("", coordinate: interpolate(fullPath, progress), anchor: .center) {
                        Circle()
                            .fill(.white)
                            .frame(width: 12, height: 12)
                            .overlay(Circle().stroke(Theme.lostRed, lineWidth: 3))
                            .shadow(radius: 2)
                    }
                }

                Annotation("建議搜尋中心", coordinate: prediction.searchCenter, anchor: .center) {
                    Image(systemName: "scope")
                        .font(.title3.bold())
                        .foregroundStyle(Theme.lostRed)
                }
            }
            .mapStyle(.standard(pointsOfInterest: .excludingAll))
            .frame(maxHeight: .infinity)
            .task(id: fullPath.count) {
                // 沿著軌跡移動的小圓點，呈現「動態移動線條」
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(80))
                    progress = progress >= 1 ? 0 : progress + 0.01
                }
            }

            summaryPanel(prediction)
        }
        .navigationTitle("路徑分析")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: snapToRoads) { _, isOn in
            Task { await updateSnapping(isOn, coordinates: prediction.points.map(\.coordinate.clCoordinate)) }
        }
    }

    private func summaryPanel(_ prediction: PathPrediction) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("可擬路徑", systemImage: "sparkles").font(.headline)
                    Spacer()
                    if let heading = prediction.headingText {
                        TagLabel(text: "往\(heading)", color: Theme.lostRed, symbol: "location.north.fill")
                    }
                    TagLabel(text: "半徑 \(Int(prediction.searchRadius)) m", color: Theme.orange, symbol: "scope")
                }
                Text(prediction.summary).font(.subheadline)

                HStack(spacing: 14) {
                    legend(AnyView(LinearGradient(colors: [Theme.sightingYellow, Theme.lostRed], startPoint: .leading, endPoint: .trailing)
                        .frame(width: 26, height: 5).clipShape(Capsule())), "時間 舊→新")
                    legend(AnyView(Capsule().stroke(Theme.lostRed, style: StrokeStyle(lineWidth: 2, dash: [3, 3])).frame(width: 26, height: 5)), "推算方向")
                    legend(AnyView(Circle().stroke(Theme.orange, lineWidth: 1.5).frame(width: 12, height: 12)), "搜尋範圍")
                }
                .font(.caption)
                .foregroundStyle(.secondary)

                Toggle(isOn: $snapToRoads) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("吸附到實際道路")
                        Text("使用 Apple 地圖步行路線，需要網路").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .disabled(isSnapping)

                Divider()
                Text("目擊時間軸").font(.headline)
                ForEach(Array(prediction.points.enumerated()), id: \.element.id) { index, point in
                    HStack(spacing: 10) {
                        Text(point.isLostPoint ? "失" : "\(index)")
                            .font(.caption.bold())
                            .foregroundStyle(.white)
                            .frame(width: 22, height: 22)
                            .background(Circle().fill(point.isLostPoint ? Theme.lostRed : (point.isConfirmed ? Theme.orange : Theme.sightingYellow)))
                        VStack(alignment: .leading, spacing: 1) {
                            Text(point.label).font(.subheadline.weight(.medium))
                            Text(point.date.fullText).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .padding()
        }
        .frame(height: 300)
        .background(Theme.card)
    }

    private func legend(_ swatch: AnyView, _ text: String) -> some View {
        HStack(spacing: 5) {
            swatch
            Text(text)
        }
    }

    private func updateSnapping(_ isOn: Bool, coordinates: [CLLocationCoordinate2D]) async {
        guard isOn else { snapped = nil; return }
        isSnapping = true
        snapped = await PathPredictor.roadSnapped(coordinates)
        isSnapping = false
        if snapped == nil {
            snapToRoads = false
            store.showToast("無法取得道路路線，請確認網路連線", symbol: "wifi.exclamationmark")
        }
    }

    /// 依照長度比例在折線上取點
    private func interpolate(_ path: [CLLocationCoordinate2D], _ t: Double) -> CLLocationCoordinate2D {
        guard path.count > 1 else { return path.first ?? Coordinate.taichung.clCoordinate }
        var lengths: [Double] = []
        for (a, b) in zip(path, path.dropFirst()) { lengths.append(PathPredictor.distance(a, b)) }
        let total = lengths.reduce(0, +)
        guard total > 0 else { return path[0] }
        var target = t * total
        for (index, length) in lengths.enumerated() {
            if target <= length {
                let f = length == 0 ? 0 : target / length
                let a = path[index], b = path[index + 1]
                return CLLocationCoordinate2D(latitude: a.latitude + (b.latitude - a.latitude) * f,
                                              longitude: a.longitude + (b.longitude - a.longitude) * f)
            }
            target -= length
        }
        return path[path.count - 1]
    }
}
