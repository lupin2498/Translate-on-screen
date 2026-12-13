import Foundation

/// Màu nền của một vùng chữ trên ảnh.
struct RegionStyle: Equatable {
    var background: RGB
    /// Nền một màu rõ ràng (không phải ảnh chụp hay vùng chuyển màu mạnh).
    var flat: Bool

    /// Khoảng cách giữa hai màu: chênh lệch lớn nhất trên một kênh (0...255).
    static func distance(_ a: RGB, _ b: RGB) -> Int {
        max(abs(a.r - b.r), abs(a.g - b.g), abs(a.b - b.b))
    }

    /// Hai vùng chữ nằm trên hai nền khác màu rõ rệt (ô, khung, băng màu khác nhau): không cùng một
    /// đoạn. Chỉ kết luận khi cả hai nền đều phẳng; chữ trên ảnh chụp thì không so được.
    static func backgroundsDiffer(_ a: RegionStyle?, _ b: RegionStyle?) -> Bool {
        guard let a = a, let b = b, a.flat, b.flat else { return false }
        return distance(a.background, b.background) > 60
    }
}

extension PixelBuffer {
    private static func pack(_ r: Int, _ g: Int, _ b: Int) -> UInt32 {
        UInt32(r) << 16 | UInt32(g) << 8 | UInt32(b)
    }

    private static func unpack(_ c: UInt32) -> (r: Int, g: Int, b: Int) {
        (Int(c >> 16) & 0xFF, Int(c >> 8) & 0xFF, Int(c) & 0xFF)
    }

    /// Lấy mẫu thưa các điểm ảnh trong vùng [x0, x1) x [y0, y1): tối đa khoảng `across` x `down` điểm.
    private func samples(_ x0: Int, _ y0: Int, _ x1: Int, _ y1: Int, across: Int, down: Int) -> [UInt32] {
        if x1 <= x0 || y1 <= y0 { return [] }
        let stepX = max(1, (x1 - x0) / max(1, across))
        let stepY = max(1, (y1 - y0) / max(1, down))
        var out: [UInt32] = []
        out.reserveCapacity(((x1 - x0) / stepX + 1) * ((y1 - y0) / stepY + 1))
        var y = y0
        var rowIndex = 0
        while y < y1 {
            // Lệch điểm bắt đầu theo từng hàng để không trùng nhịp với hoạ tiết lặp lại
            var x = x0 + (rowIndex * 7) % stepX
            rowIndex += 1
            let row = y * bytesPerRow
            while x < x1 {
                let o = row + x * 4
                if o + 2 < data.count {
                    out.append(Self.pack(Int(data[o]), Int(data[o + 1]), Int(data[o + 2])))
                }
                x += stepX
            }
            y += stepY
        }
        return out
    }

    /// Màu chiếm nhiều nhất trong các mẫu và tỉ lệ mẫu thuộc về nó. Gom theo ô màu thô rồi tinh
    /// chỉnh quanh tâm, để nhiễu nén ảnh không chia một màu nền thành nhiều ô.
    static func dominant(_ samples: [UInt32], tolerance: Int = 28) -> (color: RGB, share: Double)? {
        if samples.isEmpty { return nil }
        var count = [Int](repeating: 0, count: 4096)
        var sumR = [Int](repeating: 0, count: 4096)
        var sumG = [Int](repeating: 0, count: 4096)
        var sumB = [Int](repeating: 0, count: 4096)
        for s in samples {
            let c = unpack(s)
            let key = (c.r >> 4) << 8 | (c.g >> 4) << 4 | (c.b >> 4)
            count[key] += 1
            sumR[key] += c.r
            sumG[key] += c.g
            sumB[key] += c.b
        }
        var best = 0
        for key in 1..<4096 where count[key] > count[best] { best = key }
        var center = (r: sumR[best] / count[best], g: sumG[best] / count[best], b: sumB[best] / count[best])
        var members = count[best]
        for _ in 0..<2 {
            var n = 0
            var r = 0
            var g = 0
            var b = 0
            for s in samples {
                let c = unpack(s)
                if abs(c.r - center.r) <= tolerance && abs(c.g - center.g) <= tolerance && abs(c.b - center.b) <= tolerance {
                    n += 1
                    r += c.r
                    g += c.g
                    b += c.b
                }
            }
            if n == 0 { break }
            center = (r / n, g / n, b / n)
            members = n
        }
        return (RGB(center.r, center.g, center.b), Double(members) / Double(samples.count))
    }

    /// Màu nền của vùng chữ `rect` (toạ độ pixel).
    ///
    /// Lấy màu chiếm đa số bên trong khung; với chữ rất đậm hoặc có viền (nét chữ chiếm phần lớn
    /// khung, như tiêu đề chữ trắng viền đen) thì lấy theo dải hẹp ngay bên ngoài khung.
    /// - Parameter lineHeight: chiều cao một dòng chữ trong khung (mặc định: cả khung là một dòng).
    func regionStyle(of rect: CGRect, lineHeight: CGFloat? = nil) -> RegionStyle? {
        let x0 = max(0, Int(rect.minX.rounded(.down)))
        let y0 = max(0, Int(rect.minY.rounded(.down)))
        let x1 = min(width, Int(rect.maxX.rounded(.up)))
        let y1 = min(height, Int(rect.maxY.rounded(.up)))
        if x1 <= x0 || y1 <= y0 { return nil }
        let inner = samples(x0, y0, x1, y1, across: 96, down: 40)
        let line = lineHeight ?? CGFloat(y1 - y0)
        let margin = Int(min(16, max(3, (0.14 * line).rounded())))
        let ox0 = max(0, x0 - 1 - margin)
        let oy0 = max(0, y0 - 1 - margin)
        let ox1 = min(width, x1 + 1 + margin)
        let oy1 = min(height, y1 + 1 + margin)
        var ring = samples(ox0, oy0, ox1, max(oy0, y0 - 1), across: 96, down: margin)
        ring += samples(ox0, min(oy1, y1 + 1), ox1, oy1, across: 96, down: margin)
        ring += samples(ox0, y0, max(ox0, x0 - 1), y1, across: margin, down: 40)
        ring += samples(min(ox1, x1 + 1), y0, ox1, y1, across: margin, down: 40)
        let innerTop = Self.dominant(inner)
        let ringTop = Self.dominant(ring)
        let background: RGB
        let flat: Bool
        if let i = innerTop, i.share >= 0.5 {
            background = i.color
            flat = true
        } else if let r = ringTop, r.share >= 0.5 {
            background = r.color
            flat = true
        } else if let r = ringTop, let i = innerTop {
            background = r.share >= i.share ? r.color : i.color
            flat = false
        } else if let any = innerTop ?? ringTop {
            background = any.color
            flat = false
        } else {
            return nil
        }
        return RegionStyle(background: background, flat: flat)
    }

    /// Khung ôm sát nét chữ của một đoạn chữ, khi `rect` chỉ là khung ước lượng (lệch tới nửa chữ).
    ///
    /// Xét các điểm ảnh có nét (khác màu `background`) quanh `rect`. Đường kẻ (gạch chân, viền ô
    /// của bảng) bị loại trước: đó là những mảng nét liền, dẹt và dài hơn hẳn một chữ. Phần còn
    /// lại gom theo cột thành từng cụm: cụm nào nằm quá nửa trong `rect` thì thuộc về đoạn chữ, cụm
    /// khác là của chữ bên cạnh. Trả về nil khi không xác định được (nét kéo ra tới mép vùng xét,
    /// không thấy nét...) — khi đó giữ khung cũ.
    /// - Parameter glyphs: số chữ của đoạn (để ước lượng bề ngang một chữ).
    func inkBounds(around rect: CGRect, background: RGB, glyphs: Int, threshold: Int = 60) -> CGRect? {
        let reach = Int((0.6 * rect.height).rounded(.up))
        let bx0 = Int(rect.minX.rounded())
        let bx1 = Int(rect.maxX.rounded())
        let x0 = max(0, bx0 - reach)
        let x1 = min(width, bx1 + reach)
        let y0 = max(0, Int(rect.minY.rounded()))
        let y1 = min(height, Int(rect.maxY.rounded()))
        let w = x1 - x0
        let rows = y1 - y0
        if bx1 - bx0 < 4 || w < 4 || rows < 4 { return nil }
        // Bản đồ nét của vùng xét
        var ink = [Bool](repeating: false, count: w * rows)
        for y in y0..<y1 {
            var o = y * bytesPerRow + x0 * 4
            let base = (y - y0) * w
            for x in 0..<w {
                if o + 2 < data.count {
                    let dr = abs(Int(data[o]) - background.r)
                    let dg = abs(Int(data[o + 1]) - background.g)
                    let db = abs(Int(data[o + 2]) - background.b)
                    if dr > threshold || dg > threshold || db > threshold { ink[base + x] = true }
                }
                o += 4
            }
        }
        // Loại đường kẻ: mảng nét liền nhau, dẹt và dài hơn một chữ (kẻ ngang), hoặc mảnh và cao
        // suốt vùng xét (kẻ dọc)
        let glyphWidth = max(4, (bx1 - bx0) / max(1, glyphs))
        let longEnough = glyphs > 1 ? 12 * glyphWidth / 10 : 16 * glyphWidth / 10
        var seen = [Bool](repeating: false, count: w * rows)
        var stack: [Int] = []
        var members: [Int] = []
        for start in 0..<(w * rows) where ink[start] && !seen[start] {
            members.removeAll(keepingCapacity: true)
            var minX = w
            var maxX = -1
            var minY = rows
            var maxY = -1
            seen[start] = true
            stack.append(start)
            while let p = stack.popLast() {
                members.append(p)
                let px = p % w
                let py = p / w
                minX = min(minX, px)
                maxX = max(maxX, px)
                minY = min(minY, py)
                maxY = max(maxY, py)
                for ny in max(0, py - 1)...min(rows - 1, py + 1) {
                    for nx in max(0, px - 1)...min(w - 1, px + 1) {
                        let q = ny * w + nx
                        if ink[q] && !seen[q] {
                            seen[q] = true
                            stack.append(q)
                        }
                    }
                }
            }
            let cw = maxX - minX + 1
            let ch = maxY - minY + 1
            let horizontalRule = 2 * cw >= 5 * ch && cw >= longEnough
            let verticalRule = 20 * ch >= 19 * rows && 10 * cw <= rows
            if horizontalRule || verticalRule {
                for m in members { ink[m] = false }
            }
        }
        var colCount = [Int](repeating: 0, count: w)
        for r in 0..<rows {
            let base = r * w
            for x in 0..<w where ink[base + x] { colCount[x] += 1 }
        }
        // Các cụm cột có nét (bỏ qua khe 1 cột)
        var runs: [(lo: Int, hi: Int)] = []
        var start: Int?
        for x in 0..<w {
            if colCount[x] >= 2 {
                if start == nil { start = x }
            } else if let s = start {
                runs.append((s, x))
                start = nil
            }
        }
        if let s = start { runs.append((s, w)) }
        var merged: [(lo: Int, hi: Int)] = []
        for r in runs {
            if let last = merged.last, r.lo - last.hi <= 1 {
                merged[merged.count - 1].hi = r.hi
            } else {
                merged.append(r)
            }
        }
        let boxLo = bx0 - x0
        let boxHi = bx1 - x0
        let chosen = merged.filter { r in
            let inside = min(r.hi, boxHi) - max(r.lo, boxLo)
            return inside > 0 && 2 * inside >= r.hi - r.lo
        }
        guard let first = chosen.first, let last = chosen.last else { return nil }
        // Nét chạm mép vùng xét: chưa thấy hết, không kết luận được
        if (first.lo == 0 && x0 > 0) || (last.hi == w && x1 < width) { return nil }
        var top: Int?
        var bottom = 0
        for r in 0..<rows {
            let base = r * w
            var n = 0
            var x = first.lo
            while x < last.hi {
                if ink[base + x] { n += 1 }
                x += 1
            }
            if n >= 2 {
                if top == nil { top = r }
                bottom = r + 1
            }
        }
        guard let t = top, bottom - t >= 4, last.hi - first.lo >= 4 else { return nil }
        return CGRect(x: x0 + first.lo, y: y0 + t, width: last.hi - first.lo, height: bottom - t)
    }

    /// Tỉ lệ điểm ảnh khác màu `background` (lệch quá `threshold` trên một kênh) trong `rect`.
    func inkShare(in rect: CGRect, background: RGB, threshold: Int = 60) -> Double {
        let x0 = max(0, Int(rect.minX.rounded(.up)))
        let y0 = max(0, Int(rect.minY.rounded(.up)))
        let x1 = min(width, Int(rect.maxX.rounded(.down)))
        let y1 = min(height, Int(rect.maxY.rounded(.down)))
        let all = samples(x0, y0, x1, y1, across: 64, down: 48)
        if all.isEmpty { return 0 }
        var n = 0
        for s in all {
            let c = Self.unpack(s)
            if abs(c.r - background.r) > threshold || abs(c.g - background.g) > threshold || abs(c.b - background.b) > threshold {
                n += 1
            }
        }
        return Double(n) / Double(all.count)
    }
}

/// Tra cứu màu nền, nét chữ của các vùng trên một ảnh; nhớ kết quả đã tính.
final class StyleProbe {
    private let pixels: PixelBuffer
    private var cache: [String: RegionStyle] = [:]
    private var missing: Set<String> = []

    init(_ pixels: PixelBuffer) {
        self.pixels = pixels
    }

    func style(_ rect: CGRect) -> RegionStyle? {
        let key = "\(Int(rect.minX.rounded())),\(Int(rect.minY.rounded())),\(Int(rect.width.rounded())),\(Int(rect.height.rounded()))"
        if let hit = cache[key] { return hit }
        if missing.contains(key) { return nil }
        if let style = pixels.regionStyle(of: rect) {
            cache[key] = style
            return style
        }
        missing.insert(key)
        return nil
    }

    func backgroundsDiffer(_ a: CGRect, _ b: CGRect) -> Bool {
        RegionStyle.backgroundsDiffer(style(a), style(b))
    }

    /// Khung ôm sát nét chữ quanh khung ước lượng `rect`; nil nếu nền không phẳng hoặc không xác
    /// định được.
    /// - Parameter glyphs: số chữ của đoạn.
    func inkBounds(_ rect: CGRect, glyphs: Int) -> CGRect? {
        guard let style = style(rect), style.flat else { return nil }
        return pixels.inkBounds(around: rect, background: style.background, glyphs: glyphs)
    }

    /// Có hình (biểu tượng, emoji) nằm trong khoảng trống giữa hai mảnh chữ cùng hàng `a` (trái) và
    /// `b` (phải) không. Chỉ xét được khi nền quanh `a` phẳng.
    func hasInk(between a: CGRect, and b: CGRect) -> Bool {
        guard let style = style(a), style.flat, b.minX - a.maxX >= 3 else { return false }
        var top = max(a.minY, b.minY)
        var bottom = min(a.maxY, b.maxY)
        if bottom - top < 2 {
            top = a.minY
            bottom = a.maxY
        }
        let gap = CGRect(x: a.maxX + 1, y: top, width: b.minX - a.maxX - 2, height: bottom - top)
        return pixels.inkShare(in: gap, background: style.background) >= 0.1
    }
}

/// Quy tắc bổ sung khi ghép dòng thành đoạn, dựa trên kiểu chữ.
enum LineStyleRules {
    /// Dòng IN HOA toàn bộ rồi tới dòng viết thường mở đầu bằng chữ hoa: tiêu đề và thân bài.
    static func capsBreak(_ prev: String, _ next: String) -> Bool {
        guard TextPrep.isAllCaps(prev), !TextPrep.isAllCaps(next) else { return false }
        guard let first = next.first(where: { $0.isAlpha }) else { return false }
        return first.isUpper && next.contains { $0.isLower }
    }

    /// Mảnh bên phải viết tiếp câu của mảnh bên trái (chưa hết câu, chữ thường).
    static func continues(_ left: String, _ right: String) -> Bool {
        if ParagraphBuilder.endsSentence(left) { return false }
        guard let first = right.trimmingStart(ParagraphBuilder.leading).first else { return false }
        return first.isAlpha && first.isLower
    }
}
