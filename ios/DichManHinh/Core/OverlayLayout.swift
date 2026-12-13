import Foundation

/// Kích thước dùng khi vẽ bản dịch lên ảnh, tính theo "đơn vị" (≈ 1 pt của màn hình điện thoại):
/// ảnh chụp màn hình có độ phân giải gấp 2–3 lần số điểm, nên mọi kích thước nhân theo bề ngang ảnh.
struct OverlayMetrics: Equatable {
    let unit: CGFloat

    init(unit: CGFloat) {
        self.unit = max(0.5, unit)
    }

    /// Coi cạnh ngắn của ảnh tương đương màn hình rộng 390 pt.
    init(imageSize: CGSize) {
        self.init(unit: min(imageSize.width, imageSize.height) / 390)
    }

    var minText: CGFloat { CGFloat(OverlayStyle.minSize) * unit }
    var maxAuto: CGFloat { 28 * unit }
    var pad: CGFloat { 2 * unit }
    var radius: CGFloat { 3 * unit }
    var outlineWidth: CGFloat { 2.5 * unit }
    var borderWidth: CGFloat { 1 * unit }
    var minWidth: CGFloat { 40 * unit }
    var step: CGFloat { 0.5 * unit }
}

/// Một khối bản dịch đã bố trí: khung nền, cỡ chữ và chiều cao phần chữ.
struct LaidBlock: Equatable {
    var rect: CGRect
    var fontSize: CGFloat
    var textHeight: CGFloat
    var padding: CGFloat

    /// Vùng vẽ chữ (bên trong lề).
    var textRect: CGRect { rect.insetBy(dx: padding, dy: padding) }
}

/// Bố trí các khối bản dịch đè lên vị trí chữ gốc theo `OverlayStyle`.
enum OverlayLayout {
    /// Đo chiều cao của `text` khi xuống dòng trong bề ngang `width` với cỡ chữ `fontSize`.
    typealias Measure = (_ text: String, _ fontSize: CGFloat, _ width: CGFloat) -> CGFloat

    /// - Parameters:
    ///   - lineCounts: số dòng của chữ gốc trong mỗi khối (để ước lượng cỡ chữ khi tự động).
    ///   - bounds: kích thước ảnh, để khối không tràn ra ngoài.
    static func layout(
        rects: [CGRect], texts: [String], lineCounts: [Int], bounds: CGSize,
        style: OverlayStyle, metrics: OverlayMetrics, measure: Measure
    ) -> [LaidBlock] {
        let pad = metrics.pad
        return rects.indices.map { i in
            let lines = CGFloat(max(1, i < lineCounts.count ? lineCounts[i] : 1))
            let src = rects[i]
            // Khung OCR ôm sát nét chữ: nới ra một chút để che hết chữ gốc (dấu, nét thấp)
            let lineH = src.height / lines
            let dx = max(pad, lineH * 0.15)
            let dy = lineH * 0.12
            var left = max(0, src.minX - dx)
            let top = max(0, src.minY - dy)
            var right = src.maxX + dx
            var bottom = src.maxY + dy
            if bounds.width > 0 { right = min(right, bounds.width) }
            let minW = metrics.minWidth + pad * 2
            if right - left < minW {
                right = left + minW
                if bounds.width > 0 && right > bounds.width {
                    left = max(0, bounds.width - minW)
                    right = left + minW
                }
            }
            var r = CGRect(x: left, y: top, width: right - left, height: bottom - top)
            let w = max(1, (r.width - pad * 2).rounded(.down))
            let text = i < texts.count ? texts[i] : ""
            let avail = r.height - pad * 2
            var size: CGFloat
            var height: CGFloat
            if style.autoSize {
                size = min(metrics.maxAuto, max(metrics.minText, avail / lines / 1.2))
                height = measure(text, size, w)
                while height > avail && size > metrics.minText {
                    size = max(metrics.minText, size - metrics.step)
                    height = measure(text, size, w)
                }
            } else {
                size = CGFloat(style.textSize) * metrics.unit
                height = measure(text, size, w)
            }
            let needH = height + pad * 2
            if needH > r.height {
                bottom = r.minY + needH
                r.size.height = needH
                // Nếu tràn khỏi đáy ảnh thì đẩy khối lên trên
                if bounds.height > 0 && bottom > bounds.height {
                    let shift = min(bottom - bounds.height, r.minY)
                    r.origin.y -= shift
                }
            }
            return LaidBlock(rect: r, fontSize: size, textHeight: height, padding: pad)
        }
    }
}
