import UIKit
import Vision
import CoreML

/// AI 影像分析結果：物種偵測、毛色初判、影像特徵向量
struct AIAnalysis {
    var species: Species?
    var confidence: Float = 0
    var colors: Set<FurColor> = []
    /// ResNet50 特徵向量：2048 個 Float32（已 L2 正規化）存成 Data
    var featurePrint: Data?
    /// YOLOv8n-seg 偵測到的寵物方框（原圖像素座標，原點左上）
    var boundingBox: CGRect?
    /// 去背、裁切後送進 ResNet50 的影像（除錯用）
    var subjectImage: CGImage?

    var summary: String {
        var parts: [String] = []
        if let species {
            parts.append("YOLOv8 去背：\(species.rawValue) \(Int(confidence * 100))%")
        } else {
            parts.append("YOLOv8 未偵測到貓狗")
        }
        if !colors.isEmpty {
            parts.append("毛色：" + FurColor.allCases.filter(colors.contains).map(\.rawValue).joined(separator: "、"))
        }
        parts.append(featurePrint != nil ? "已建立 ResNet50 特徵向量" : "特徵向量建立失敗")
        return parts.joined(separator: " · ")
    }
}

/// 裝置端 AI：YOLOv8n-seg 去背 → ResNet50 特徵向量 → 餘弦相似度
///
/// 1. YOLOv8n-seg（Core ML）找出畫面中的貓（cat）或狗（dog），取信心度最高的一隻，並算出牠的輪廓遮罩。
///    照片先「等比縮放＋灰邊補成 640×640」（與 Ultralytics／Python 相同），不交給 Vision 拉伸，
///    實測 Vision 拉伸後的偵測結果會和 Python 不同。
/// 2. 去背：遮罩外的像素塗成灰色，再依方框外擴 8% 裁切出寵物
/// 3. ResNet50（ImageNet V2，去掉分類層）把去背後的影像轉成 2048 維特徵向量
/// 4. 兩張照片的影像相似度 = 兩個向量的餘弦相似度
///
/// 兩個模型由 AIModel/export_coreml.py 從 PyTorch 轉換而來，並已驗證與 PyTorch 輸出一致；
/// Mac 上的 AIModel/compare.py、evaluate.py 用的是同一套模型與前處理。
enum PetAI {
    static let embeddingLength = 2048
    static let minimumConfidence: Float = 0.25

    static let yoloInputSide = 640
    /// 去背後的背景色（ImageNet 平均色，與 Python 的 BACKGROUND_GRAY 相同）
    static let backgroundGray: (r: UInt8, g: UInt8, b: UInt8) = (124, 116, 104)

    /// 模型只載入一次（第一次分析照片時）
    private static let segmenter = loadModel("YOLOv8nSeg")
    private static let embedder = loadModel("PetResNet50").flatMap { try? VNCoreMLModel(for: $0) }

    private static func loadModel(_ name: String) -> MLModel? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "mlmodelc") else {
            print("PetAI：App 裡找不到 \(name).mlmodelc")
            return nil
        }
        let configuration = MLModelConfiguration()
        #if targetEnvironment(simulator)
        configuration.computeUnits = .cpuOnly // 模擬器沒有 Neural Engine
        #endif
        do {
            return try MLModel(contentsOf: url, configuration: configuration)
        } catch {
            print("PetAI：載入 \(name) 失敗：\(error)")
            return nil
        }
    }

    static func analyze(_ image: UIImage) async -> AIAnalysis {
        let normalized = image.resized(maxDimension: 1024)
        guard let cgImage = normalized.cgImage else { return AIAnalysis() }
        return await Task.detached(priority: .userInitiated) {
            runAnalysis(on: cgImage)
        }.value
    }

    static func featurePrint(for image: UIImage) async -> Data? {
        await analyze(image).featurePrint
    }

    /// 影像相似度 = 兩個 ResNet50 特徵向量的餘弦相似度（0...1）
    static func similarity(_ a: Data, _ b: Data) -> Double? {
        guard let x = vector(from: a), let y = vector(from: b) else { return nil }
        var dot: Float = 0, normX: Float = 0, normY: Float = 0
        for i in 0..<embeddingLength {
            dot += x[i] * y[i]
            normX += x[i] * x[i]
            normY += y[i] * y[i]
        }
        guard normX > 0, normY > 0 else { return nil }
        return Double(min(1, max(0, dot / (normX.squareRoot() * normY.squareRoot()))))
    }

    /// 舊版（Apple Vision）存下來的特徵資料長度不同，直接略過，改用結構化特徵比對
    private static func vector(from data: Data) -> [Float]? {
        guard data.count == embeddingLength * MemoryLayout<Float>.size else { return nil }
        return data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
    }

    // MARK: - Core ML 實作

    private static func runAnalysis(on cgImage: CGImage) -> AIAnalysis {
        var result = AIAnalysis()

        // 1. YOLOv8n-seg：找出信心度最高的貓或狗與牠的輪廓
        // 2. 去背並裁切（沒偵測到就用整張照片）
        if let pet = segmentPet(in: cgImage) {
            result.boundingBox = pet.box
            result.species = pet.species
            result.confidence = pet.confidence
            result.subjectImage = pet.subject
        }
        let subject = result.subjectImage ?? cgImage
        // 毛色用「只裁切、不塗灰」的影像估計，以免灰色背景被算成灰毛
        result.colors = estimateFurColors(crop(cgImage, to: result.boundingBox) ?? cgImage)

        // 3. ResNet50：短邊縮到 224、取中間 224×224（與 Python 的前處理相同）→ 2048 維特徵向量
        if let embedder {
            let request = VNCoreMLRequest(model: embedder)
            request.imageCropAndScaleOption = .centerCrop
            do {
                try VNImageRequestHandler(cgImage: subject, orientation: .up, options: [:]).perform([request])
                if let array = (request.results?.first as? VNCoreMLFeatureValueObservation)?.featureValue.multiArrayValue,
                   array.count == embeddingLength {
                    let values = (0..<embeddingLength).map { array[$0].floatValue }
                    result.featurePrint = values.withUnsafeBufferPointer { Data(buffer: $0) }
                }
            } catch {
                print("PetAI：ResNet50 特徵向量失敗：\(error)")
            }
        }
        return result
    }

    private struct Segmentation {
        var box: CGRect // 原圖像素座標（原點左上）
        var species: Species
        var confidence: Float
        var subject: CGImage? // 去背、裁切後的寵物
    }

    /// YOLOv8n-seg：等比縮放＋灰邊補成 640×640 → 找出最高分的貓或狗 → 算出輪廓遮罩 → 去背
    /// 模型輸出（沒有內建 NMS，只要最高分的一隻，所以也不需要 NMS）：
    ///   [1, 116, 8400]：8400 個候選框，每個有 4（中心 x、y、寬、高，640 座標）+ 80（類別分數）+ 32（遮罩係數）
    ///   [1, 32, 160, 160]：32 張遮罩原型；遮罩 = sigmoid(係數 · 原型)
    private static func segmentPet(in image: CGImage) -> Segmentation? {
        guard let segmenter, let input = letterboxed(image),
              let features = try? MLDictionaryFeatureProvider(dictionary: ["image": MLFeatureValue(pixelBuffer: input.buffer)]),
              let output = try? segmenter.prediction(from: features)
        else { return nil }

        var predictionArray: MLMultiArray?, prototypeArray: MLMultiArray?
        for name in output.featureNames {
            guard let array = output.featureValue(for: name)?.multiArrayValue else { continue }
            if array.shape.count == 3 { predictionArray = array }
            if array.shape.count == 4 { prototypeArray = array }
        }
        guard let predictionArray, let prototypeArray else { return nil }
        let channels = predictionArray.shape[1].intValue
        let anchors = predictionArray.shape[2].intValue
        let maskDim = prototypeArray.shape[1].intValue
        let maskSide = prototypeArray.shape[2].intValue
        let classes = channels - 4 - maskDim
        let predictions = floats(predictionArray), prototypes = floats(prototypeArray)
        guard classes > 16, predictions.count == channels * anchors, prototypes.count == maskDim * maskSide * maskSide else { return nil }
        func value(_ channel: Int, _ anchor: Int) -> Float { predictions[channel * anchors + anchor] }

        // COCO 類別：15 = cat、16 = dog；這個候選框分數最高的類別必須是貓或狗
        var bestAnchor = -1, bestScore: Float = 0, bestIsCat = true
        for anchor in 0..<anchors {
            let cat = value(4 + 15, anchor), dog = value(4 + 16, anchor)
            let pet = max(cat, dog)
            guard pet >= minimumConfidence, pet > bestScore else { continue }
            guard !(0..<classes).contains(where: { value(4 + $0, anchor) > pet }) else { continue }
            (bestAnchor, bestScore, bestIsCat) = (anchor, pet, cat >= dog)
        }
        guard bestAnchor >= 0 else { return nil }

        let cx = CGFloat(value(0, bestAnchor)), cy = CGFloat(value(1, bestAnchor))
        let w = CGFloat(value(2, bestAnchor)), h = CGFloat(value(3, bestAnchor))
        let letterboxBox = CGRect(x: cx - w / 2, y: cy - h / 2, width: w, height: h)
        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        let box = CGRect(
            x: (letterboxBox.minX - input.padX) / input.scale, y: (letterboxBox.minY - input.padY) / input.scale,
            width: letterboxBox.width / input.scale, height: letterboxBox.height / input.scale
        ).intersection(bounds)

        // 遮罩：sigmoid(係數 · 原型)，方框外設為 0（與 Ultralytics 的 process_mask / crop_mask 相同）
        let coefficients = (0..<maskDim).map { value(4 + classes + $0, bestAnchor) }
        let ratio = CGFloat(maskSide) / CGFloat(yoloInputSide)
        let maskBox = CGRect(x: letterboxBox.minX * ratio, y: letterboxBox.minY * ratio,
                             width: letterboxBox.width * ratio, height: letterboxBox.height * ratio)
        let plane = maskSide * maskSide
        var mask = [Float](repeating: 0, count: plane)
        for y in 0..<maskSide where CGFloat(y) >= maskBox.minY && CGFloat(y) < maskBox.maxY {
            for x in 0..<maskSide where CGFloat(x) >= maskBox.minX && CGFloat(x) < maskBox.maxX {
                var sum: Float = 0
                for k in 0..<maskDim { sum += coefficients[k] * prototypes[k * plane + y * maskSide + x] }
                mask[y * maskSide + x] = 1 / (1 + exp(-sum))
            }
        }

        let subject = backgroundRemoved(image, box: box, mask: mask, maskSide: maskSide, scale: input.scale, padX: input.padX, padY: input.padY)
        return Segmentation(box: box, species: bestIsCat ? .cat : .dog, confidence: bestScore, subject: subject)
    }

    /// 去背：依方框外擴 8% 裁切，遮罩外（< 0.5）的像素塗成灰色
    private static func backgroundRemoved(
        _ image: CGImage, box: CGRect, mask: [Float], maskSide: Int, scale: CGFloat, padX: CGFloat, padY: CGFloat
    ) -> CGImage? {
        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        let region = box.insetBy(dx: -box.width * 0.08, dy: -box.height * 0.08).intersection(bounds).integral
        guard region.width >= 8, region.height >= 8 else { return nil }
        let width = Int(region.width), height = Int(region.height)
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), let data = context.data else { return nil }
        // CGContext 原點在左下：把原圖平移，讓 region 剛好落在畫布上
        context.draw(image, in: CGRect(x: -region.minX, y: region.maxY - CGFloat(image.height),
                                       width: CGFloat(image.width), height: CGFloat(image.height)))

        let pixels = data.bindMemory(to: UInt8.self, capacity: width * height * 4)
        let ratio = CGFloat(maskSide) / CGFloat(yoloInputSide)
        for row in 0..<height {
            for column in 0..<width {
                // 原圖像素中心 → 640 補邊座標 → 160 遮罩座標
                let x = region.minX + CGFloat(column) + 0.5, y = region.minY + CGFloat(row) + 0.5
                let mx = (x * scale + padX) * ratio - 0.5, my = (y * scale + padY) * ratio - 0.5
                guard bilinear(mask, side: maskSide, x: mx, y: my) < 0.5 else { continue }
                let i = (row * width + column) * 4
                (pixels[i], pixels[i + 1], pixels[i + 2], pixels[i + 3]) = (backgroundGray.r, backgroundGray.g, backgroundGray.b, 255)
            }
        }
        return context.makeImage()
    }

    private static func bilinear(_ grid: [Float], side: Int, x: CGFloat, y: CGFloat) -> Float {
        let fx = min(max(x, 0), CGFloat(side - 1)), fy = min(max(y, 0), CGFloat(side - 1))
        let x0 = Int(fx), y0 = Int(fy)
        let x1 = min(x0 + 1, side - 1), y1 = min(y0 + 1, side - 1)
        let tx = Float(fx - CGFloat(x0)), ty = Float(fy - CGFloat(y0))
        let top = grid[y0 * side + x0] * (1 - tx) + grid[y0 * side + x1] * tx
        let bottom = grid[y1 * side + x0] * (1 - tx) + grid[y1 * side + x1] * tx
        return top * (1 - ty) + bottom * ty
    }

    /// MLMultiArray → [Float]（模型輸出可能是 Float32 或 Float16）
    private static func floats(_ array: MLMultiArray) -> [Float] {
        let count = array.count
        // 預期是連續排列（最後一維 stride = 1）；若不是，索引會錯，先在主控台提醒
        var expected = 1
        for (dimension, stride) in zip(array.shape, array.strides).reversed() {
            if stride.intValue != expected { print("PetAI：模型輸出不是連續排列 \(array.shape) \(array.strides)") }
            expected *= dimension.intValue
        }
        switch array.dataType {
        case .float32:
            return array.withUnsafeBufferPointer(ofType: Float.self) { Array($0.prefix(count)) }
        case .double:
            return array.withUnsafeBufferPointer(ofType: Double.self) { $0.prefix(count).map { Float($0) } }
        #if arch(arm64)
        case .float16:
            return array.withUnsafeBufferPointer(ofType: Float16.self) { $0.prefix(count).map { Float($0) } }
        #endif
        default:
            return (0..<count).map { array[$0].floatValue }
        }
    }

    /// 與 Ultralytics 相同的 letterbox：等比縮放到長邊 640，置中，其餘補灰色（114）
    private static func letterboxed(_ image: CGImage) -> (buffer: CVPixelBuffer, scale: CGFloat, padX: CGFloat, padY: CGFloat)? {
        let side = yoloInputSide
        let width = CGFloat(image.width), height = CGFloat(image.height)
        let scale = CGFloat(side) / max(width, height)
        let drawWidth = (width * scale).rounded(), drawHeight = (height * scale).rounded()
        let padX = ((CGFloat(side) - drawWidth) / 2).rounded(.down)
        let padY = ((CGFloat(side) - drawHeight) / 2).rounded(.down)

        var created: CVPixelBuffer?
        let attributes = [kCVPixelBufferCGImageCompatibilityKey: true, kCVPixelBufferCGBitmapContextCompatibilityKey: true] as CFDictionary
        guard CVPixelBufferCreate(kCFAllocatorDefault, side, side, kCVPixelFormatType_32BGRA, attributes, &created) == kCVReturnSuccess,
              let buffer = created else { return nil }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let context = CGContext(
            data: CVPixelBufferGetBaseAddress(buffer), width: side, height: side, bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else { return nil }
        context.setFillColor(red: 114 / 255, green: 114 / 255, blue: 114 / 255, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: side, height: side))
        context.interpolationQuality = .high
        // CGContext 原點在左下，所以 y 要從下方算
        context.draw(image, in: CGRect(x: padX, y: CGFloat(side) - padY - drawHeight, width: drawWidth, height: drawHeight))
        return (buffer, scale, padX, padY)
    }

    /// 依方框外擴 8% 裁切（保留耳朵、尾巴）；rect 為原圖像素座標、原點左上
    private static func crop(_ image: CGImage, to box: CGRect?) -> CGImage? {
        guard let box, box.width > 8, box.height > 8 else { return nil }
        let rect = box.insetBy(dx: -box.width * 0.08, dy: -box.height * 0.08)
            .intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return image.cropping(to: rect.integral)
    }

    /// 簡易毛色初判：縮圖後以 HSB 把像素分到黑 / 白 / 灰 / 橘 / 棕，再組合出賓士、三花等花色
    private static func estimateFurColors(_ image: CGImage) -> Set<FurColor> {
        let side = 32
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        guard let context = CGContext(
            data: &pixels, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return [] }
        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))

        var counts: [FurColor: Int] = [:]
        // 只看中央 60% 的區域，邊緣多半是背景
        let margin = side / 5
        var total = 0
        for y in margin..<(side - margin) {
            for x in margin..<(side - margin) {
                let i = (y * side + x) * 4
                let color = UIColor(
                    red: CGFloat(pixels[i]) / 255, green: CGFloat(pixels[i + 1]) / 255,
                    blue: CGFloat(pixels[i + 2]) / 255, alpha: 1
                )
                var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0
                color.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: nil)
                let bucket: FurColor?
                if brightness < 0.22 {
                    bucket = .black
                } else if saturation < 0.15 {
                    bucket = brightness > 0.75 ? .white : .gray
                } else if (0.03...0.14).contains(hue) && saturation > 0.35 {
                    bucket = brightness > 0.55 ? .orange : .brown
                } else if (0.0...0.12).contains(hue) || hue > 0.95 {
                    bucket = .brown
                } else {
                    bucket = nil
                }
                if let bucket {
                    counts[bucket, default: 0] += 1
                }
                total += 1
            }
        }
        guard total > 0 else { return [] }
        func share(_ c: FurColor) -> Double { Double(counts[c] ?? 0) / Double(total) }

        if share(.black) > 0.2 && share(.white) > 0.2 && share(.orange) > 0.1 { return [.calico] }
        if share(.black) > 0.25 && share(.white) > 0.25 { return [.tuxedo] }
        if share(.black) > 0.2 && (share(.orange) + share(.brown)) > 0.2 { return [.tortoiseshell] }

        let ranked = [FurColor.black, .white, .gray, .orange, .brown]
            .map { ($0, share($0)) }
            .filter { $0.1 > 0.18 }
            .sorted { $0.1 > $1.1 }
        return Set(ranked.prefix(2).map(\.0))
    }
}
