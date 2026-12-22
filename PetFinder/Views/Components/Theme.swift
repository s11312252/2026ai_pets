import SwiftUI

/// 品牌色取自創新創業競賽簡報（橘 #E8743B、深藍 #1F2A37）
enum Theme {
    static let orange = Color(red: 0.91, green: 0.45, blue: 0.23)
    static let navy = Color(red: 0.12, green: 0.16, blue: 0.22)
    static let lostRed = Color(red: 0.86, green: 0.23, blue: 0.20)
    static let sightingYellow = Color(red: 0.96, green: 0.70, blue: 0.10)
    static let green = Color(red: 0.24, green: 0.60, blue: 0.40)
    static let background = Color(.systemGroupedBackground)
    static let card = Color(.secondarySystemGroupedBackground)
}

extension FurColor {
    var swatch: Color {
        switch self {
        case .black: Color(red: 0.17, green: 0.17, blue: 0.18)
        case .white: Color(red: 0.93, green: 0.92, blue: 0.90)
        case .orange: Color(red: 0.94, green: 0.63, blue: 0.29)
        case .gray: Color(red: 0.60, green: 0.62, blue: 0.65)
        case .brown: Color(red: 0.55, green: 0.37, blue: 0.24)
        case .tuxedo: Color(red: 0.25, green: 0.25, blue: 0.27)
        case .tabby: Color(red: 0.65, green: 0.49, blue: 0.32)
        case .calico: Color(red: 0.91, green: 0.72, blue: 0.45)
        case .tortoiseshell: Color(red: 0.36, green: 0.23, blue: 0.13)
        case .other: Color(red: 0.55, green: 0.70, blue: 0.62)
        }
    }

    var isLight: Bool { self == .white || self == .calico || self == .orange }
}

extension Date {
    var relativeText: String {
        if abs(timeIntervalSinceNow) < 60 { return "剛剛" }
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: "zh_Hant_TW")
        formatter.unitsStyle = .short
        return formatter.localizedString(for: self, relativeTo: .now)
    }

    var fullText: String {
        formatted(.dateTime.locale(Locale(identifier: "zh_Hant_TW")).year().month().day().hour().minute())
    }
}

extension Int {
    var currencyText: String { "NT$" + formatted(.number) }
}
