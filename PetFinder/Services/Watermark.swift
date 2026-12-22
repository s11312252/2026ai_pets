import UIKit
import CryptoKit

/// 防弊浮水印：把「時間、GPS 經緯度、裝置 ID」直接畫進照片像素（不可逆），
/// 並產生驗證碼，防止盜圖或用舊照片詐領懸賞金。
enum Watermark {
    @MainActor
    static var deviceID: String {
        UIDevice.current.identifierForVendor?.uuidString ?? "UNKNOWN-DEVICE"
    }

    static func verificationCode(date: Date, coordinate: Coordinate, deviceID: String) -> String {
        let raw = "\(Int(date.timeIntervalSince1970))|\(coordinate.shortText)|\(deviceID)"
        let digest = SHA256.hash(data: Data(raw.utf8))
        return digest.prefix(5).map { String(format: "%02X", $0) }.joined()
    }

    static func apply(to image: UIImage, date: Date, coordinate: Coordinate, deviceID: String, code: String) -> UIImage {
        let base = image.resized(maxDimension: 1600)
        let size = base.size
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1

        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            base.draw(at: .zero)
            let cg = context.cgContext

            // 1. 斜向重複的淡浮水印，裁切也去不掉
            let tileFont = UIFont.boldSystemFont(ofSize: max(14, size.width * 0.032))
            let tileText = "尋回走失動物 · \(code)" as NSString
            let tileAttributes: [NSAttributedString.Key: Any] = [
                .font: tileFont,
                .foregroundColor: UIColor.white.withAlphaComponent(0.16),
            ]
            let tileSize = tileText.size(withAttributes: tileAttributes)
            let diagonal = hypot(size.width, size.height)
            cg.saveGState()
            cg.translateBy(x: size.width / 2, y: size.height / 2)
            cg.rotate(by: -.pi / 6)
            var y = -diagonal / 2
            var row = 0
            while y < diagonal / 2 {
                var x = -diagonal / 2 + (row.isMultiple(of: 2) ? 0 : tileSize.width * 0.6)
                while x < diagonal / 2 {
                    tileText.draw(at: CGPoint(x: x, y: y), withAttributes: tileAttributes)
                    x += tileSize.width * 1.3
                }
                y += tileSize.height * 3.2
                row += 1
            }
            cg.restoreGState()

            // 2. 底部資訊列
            let barHeight = max(72, size.height * 0.12)
            UIColor.black.withAlphaComponent(0.6).setFill()
            cg.fill(CGRect(x: 0, y: size.height - barHeight, width: size.width, height: barHeight))

            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "zh_Hant_TW")
            formatter.dateFormat = "yyyy/MM/dd HH:mm:ss"
            let lines = [
                "🕒 \(formatter.string(from: date))",
                "📍 \(coordinate.shortText)",
                "📱 \(deviceID.prefix(8))…  驗證碼 \(code)",
            ]
            let fontSize = barHeight * 0.2
            let attributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedDigitSystemFont(ofSize: fontSize, weight: .semibold),
                .foregroundColor: UIColor.white,
            ]
            let padding = barHeight * 0.12
            for (index, line) in lines.enumerated() {
                let origin = CGPoint(x: padding * 1.5, y: size.height - barHeight + padding + CGFloat(index) * fontSize * 1.35)
                (line as NSString).draw(at: origin, withAttributes: attributes)
            }
        }
    }
}
