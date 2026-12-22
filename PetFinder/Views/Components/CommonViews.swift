import SwiftUI

/// 寵物照片；沒有照片時用物種圖示 + 毛色當佔位圖
struct PetPhotoView: View {
    var photoID: String?
    var species: Species
    var colors: Set<FurColor> = []
    var cornerRadius: CGFloat = 12
    /// true：完整顯示照片（例如要看清楚浮水印時），不裁切
    var showsWholePhoto = false

    /// 別人上傳、本機還沒有的照片，從 Firebase 下載後放這裡
    @State private var downloaded: UIImage?

    var body: some View {
        Group {
            if let photoID, let image = ImageStore.load(photoID) ?? downloaded {
                if showsWholePhoto {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color.black)
                } else {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                }
            } else {
                placeholder
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .task(id: photoID) {
            guard let photoID, ImageStore.load(photoID) == nil else { return }
            downloaded = await CloudService.shared.fetchPhoto(id: photoID)
        }
    }

    private var placeholder: some View {
        let primary = FurColor.allCases.first(where: colors.contains) ?? .other
        return ZStack {
            LinearGradient(
                colors: [primary.swatch.opacity(0.85), primary.swatch],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
            Image(systemName: species.symbol)
                .resizable()
                .scaledToFit()
                .padding(18)
                .foregroundStyle(primary.isLight ? Color.black.opacity(0.55) : Color.white.opacity(0.9))
        }
    }
}

/// 地圖錨點：紅框 = 遺失、黃框 = 路人目擊
struct PetPin: View {
    var photoID: String?
    var species: Species
    var colors: Set<FurColor>
    var borderColor: Color
    var count: Int = 1
    var isSelected = false

    var body: some View {
        PetPhotoView(photoID: photoID, species: species, colors: colors, cornerRadius: 22)
            .frame(width: 44, height: 44)
            .overlay(Circle().stroke(borderColor, lineWidth: 3))
            .clipShape(Circle())
            .overlay(alignment: .topTrailing) {
                if count > 1 {
                    Text("\(count)")
                        .font(.caption2.bold())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Theme.navy))
                        .offset(x: 6, y: -4)
                }
            }
            .shadow(color: .black.opacity(0.25), radius: 3, y: 2)
            .scaleEffect(isSelected ? 1.25 : 1)
            .animation(.spring(duration: 0.25), value: isSelected)
    }
}

struct TagLabel: View {
    var text: String
    var color: Color = Theme.orange
    var symbol: String?
    var filled = false

    var body: some View {
        HStack(spacing: 3) {
            if let symbol { Image(systemName: symbol) }
            Text(text)
        }
        .font(.caption.weight(.semibold))
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .foregroundStyle(filled ? .white : color)
        .background(Capsule().fill(filled ? color : color.opacity(0.14)))
    }
}

/// 可多選 / 單選的膠囊按鈕
struct ChipButton: View {
    var title: String
    var isSelected: Bool
    var swatch: Color?
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let swatch {
                    Circle().fill(swatch).frame(width: 12, height: 12)
                        .overlay(Circle().stroke(.black.opacity(0.15)))
                }
                Text(title)
            }
            .font(.subheadline)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .foregroundStyle(isSelected ? .white : .primary)
            .background(Capsule().fill(isSelected ? Theme.orange : Color(.tertiarySystemFill)))
        }
        .buttonStyle(.plain)
    }
}

/// 自動換行排列
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let height = rows.last.map { $0.y + $0.height } ?? 0
        let width = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let rows = arrange(width: bounds.width, subviews: subviews)
        for row in rows {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: bounds.minY + row.y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
        }
    }

    private struct Row {
        var indices: [Int] = []
        var y: CGFloat = 0
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var current = Row()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            if !current.indices.isEmpty && current.width + spacing + size.width > width {
                rows.append(current)
                current = Row(y: current.y + current.height + spacing)
            }
            current.width += (current.indices.isEmpty ? 0 : spacing) + size.width
            current.height = max(current.height, size.height)
            current.indices.append(index)
        }
        if !current.indices.isEmpty { rows.append(current) }
        return rows
    }
}

/// 毛色多選
struct FurColorPicker: View {
    @Binding var selection: Set<FurColor>

    var body: some View {
        FlowLayout {
            ForEach(FurColor.allCases) { color in
                ChipButton(title: color.rawValue, isSelected: selection.contains(color), swatch: color.swatch) {
                    selection.formSymmetricDifference([color])
                }
            }
        }
    }
}

struct SpecialMarkPicker: View {
    @Binding var selection: Set<SpecialMark>

    var body: some View {
        FlowLayout {
            ForEach(SpecialMark.allCases) { mark in
                ChipButton(title: mark.rawValue, isSelected: selection.contains(mark)) {
                    selection.formSymmetricDifference([mark])
                }
            }
        }
    }
}

struct InfoRow: View {
    var symbol: String
    var title: String
    var value: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol)
                .foregroundStyle(Theme.orange)
                .frame(width: 20)
            Text(title)
                .foregroundStyle(.secondary)
                .frame(width: 64, alignment: .leading)
            Text(value)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.subheadline)
    }
}

struct ToastView: View {
    var toast: ToastMessage

    var body: some View {
        Label(toast.text, systemImage: toast.symbol)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .padding(.vertical, 11)
            .background(Capsule().fill(Theme.navy.opacity(0.95)))
            .shadow(color: .black.opacity(0.2), radius: 8, y: 4)
            .padding(.horizontal, 24)
    }
}

/// 右下角浮動按鈕（例如橘色 ＋）
struct FloatingButton: View {
    var symbol: String
    var title: String?
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: symbol).font(.title3.weight(.bold))
                if let title { Text(title).font(.headline) }
            }
            .foregroundStyle(.white)
            .padding(.horizontal, title == nil ? 0 : 18)
            .frame(minWidth: 56, minHeight: 56)
            .background(Capsule().fill(Theme.orange))
            .shadow(color: Theme.orange.opacity(0.4), radius: 8, y: 4)
        }
        .padding(20)
        .accessibilityLabel(title ?? "新增")
    }
}
