import UIKit

/// 將照片存成 JPEG 放在 App 的 Documents/Photos 目錄。
/// 之後串接 Supabase Storage 時，只要把 save / load 換成上傳與下載即可。
enum ImageStore {
    private static let cache = NSCache<NSString, UIImage>()

    private static var directory: URL {
        let url = URL.documentsDirectory.appending(path: "Photos", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @discardableResult
    static func save(_ image: UIImage, id: String = UUID().uuidString) -> String? {
        guard let data = image.resized(maxDimension: 1600).jpegData(compressionQuality: 0.82) else { return nil }
        do {
            try data.write(to: directory.appending(path: "\(id).jpg"), options: .atomic)
            cache.setObject(image, forKey: id as NSString)
            return id
        } catch {
            print("ImageStore save failed: \(error)")
            return nil
        }
    }

    static func load(_ id: String) -> UIImage? {
        if let cached = cache.object(forKey: id as NSString) { return cached }
        guard let image = UIImage(contentsOfFile: directory.appending(path: "\(id).jpg").path) else { return nil }
        cache.setObject(image, forKey: id as NSString)
        return image
    }

    static func deleteAll() {
        cache.removeAllObjects()
        try? FileManager.default.removeItem(at: directory)
    }
}

extension UIImage {
    /// 轉正方向並縮到最長邊不超過 maxDimension
    func resized(maxDimension: CGFloat) -> UIImage {
        let longest = max(size.width, size.height)
        let scale = longest > maxDimension ? maxDimension / longest : 1
        if scale == 1 && imageOrientation == .up { return self }
        let target = CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in
            draw(in: CGRect(origin: .zero, size: target))
        }
    }
}
