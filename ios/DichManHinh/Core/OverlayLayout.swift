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
        func lines(_ i: Int) -> CGFloat { CGFloat(max(1, i < lineCounts.count ? lineCounts[i] : 1)) }
        // 1. Khung nền của từng khối
        var frames: [CGRect] = rects.indices.map { i in
            let src = rects[i]
            // Khung OCR ôm sát nét chữ: nới ra một chút để che hết chữ gốc (dấu, nét thấp)
            let lineH = src.height / lines(i)
            let dx = max(pad, lineH * 0.15)
            let dy = lineH * 0.12
            var left = max(0, src.minX - dx)
            let top = max(0, src.minY - dy)
            var right = src.maxX + dx
            let bottom = src.maxY + dy
            if bounds.width > 0 { right = min(right, bounds.width) }
            let minW = metrics.minWidth + pad * 2
            if right - left < minW {
                right = left + minW
                if bounds.width > 0 && right > bounds.width {
                    left = max(0, bounds.width - minW)
                    right = left + minW
                }
            }
            return CGRect(x: left, y: top, width: right - left, height: bottom - top)
        }
        // 2. Hai khối nằm trên dưới sát nhau: khung nền không được lấn sang chữ của khối kia
        separate(&frames, sources: rects)
        // 3. Cỡ chữ vừa với khung
        return frames.indices.map { i in
            var r = frames[i]
            let w = max(1, (r.width - pad * 2).rounded(.down))
            let text = i < texts.count ? texts[i] : ""
            let avail = r.height - pad * 2
            var size: CGFloat
            var height: CGFloat
            if style.autoSize {
                size = min(metrics.maxAuto, max(metrics.minText, avail / lines(i) / 1.2))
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
                let bottom = r.minY + needH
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

    /// Khung nền của hai khối xếp trên dưới (cùng cột) lấn vào nhau một ít do phần nới thêm, hoặc
    /// do khung dòng của bộ nhận dạng chồng nhau: cắt cả hai tại điểm giữa khoảng giáp ranh của
    /// chữ gốc, để khối vẽ sau không che mất dòng cuối của khối vẽ trước.
    static func separate(_ frames: inout [CGRect], sources: [CGRect]) {
        for i in frames.indices {
            for j in frames.indices where i != j && i < sources.count && j < sources.count {
                let above = sources[i]
                let below = sources[j]
                // i nằm trên j (không lồng nhau)
                guard above.minY < below.minY, above.maxY < below.maxY else { continue }
                let a = frames[i]
                let b = frames[j]
                let shared = min(a.maxX, b.maxX) - max(a.minX, b.minX)
                if shared <= 0 { continue }
                let over = a.maxY - b.minY
                if over <= 0 || over > 0.5 * min(a.height, b.height) { continue }
                let cut = min(a.maxY, max(b.minY, (above.maxY + below.minY) / 2))
                frames[i].size.height = cut - a.minY
                frames[j].origin.y = cut
                frames[j].size.height = b.maxY - cut
            }
        }
    }
}
