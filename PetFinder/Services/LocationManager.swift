import CoreLocation
import Observation

@MainActor
@Observable
final class LocationManager: NSObject, CLLocationManagerDelegate {
    private(set) var coordinate: Coordinate?
    private(set) var authorization: CLAuthorizationStatus
    private(set) var currentCity: String?

    @ObservationIgnored private let manager = CLLocationManager()
    @ObservationIgnored private var lastGeocoded: Coordinate?

    override init() {
        authorization = manager.authorizationStatus
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = 30
    }

    var isAuthorized: Bool {
        authorization == .authorizedWhenInUse || authorization == .authorizedAlways
    }

    /// 有 GPS 用 GPS，否則用台中預設點（模擬器常定位在美國，方便展示）
    var bestCoordinate: Coordinate {
        if let coordinate, coordinate.isInTaiwan { return coordinate }
        return .taichung
    }

    func requestPermission() {
        if authorization == .notDetermined {
            manager.requestWhenInUseAuthorization()
        } else if isAuthorized {
            manager.startUpdatingLocation()
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            self.authorization = status
            if self.isAuthorized { self.manager.startUpdatingLocation() }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        let coordinate = Coordinate(location.coordinate)
        Task { @MainActor in
            self.coordinate = coordinate
            await self.updateCityIfNeeded(coordinate)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        print("Location error: \(error.localizedDescription)")
    }

    private func updateCityIfNeeded(_ coordinate: Coordinate) async {
        if let lastGeocoded, lastGeocoded.distance(to: coordinate) < 2000 { return }
        lastGeocoded = coordinate
        if let place = await Self.reverseGeocode(coordinate) {
            currentCity = place.city
        }
    }

    /// 反向地理編碼：座標 → (縣市, 地址)
    static func reverseGeocode(_ coordinate: Coordinate) async -> (city: String, address: String)? {
        let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        guard let placemark = try? await CLGeocoder()
            .reverseGeocodeLocation(location, preferredLocale: Locale(identifier: "zh_Hant_TW")).first
        else { return nil }

        let candidates = [placemark.administrativeArea, placemark.subAdministrativeArea, placemark.locality].compactMap { $0 }
        let city = candidates.lazy.compactMap(Taiwan.matchCity).first ?? candidates.first ?? ""
        var parts: [String] = []
        for part in [placemark.locality, placemark.subLocality, placemark.thoroughfare, placemark.subThoroughfare] {
            if let part, !part.isEmpty, !parts.contains(part), Taiwan.normalize(part) != city {
                parts.append(part)
            }
        }
        let address = Taiwan.normalize(city) + parts.joined()
        return (Taiwan.normalize(city), address.isEmpty ? (placemark.name ?? "") : address)
    }
}
