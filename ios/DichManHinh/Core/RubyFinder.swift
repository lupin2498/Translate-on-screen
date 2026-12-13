import Foundation

/// Tìm phiên âm (pinyin, furigana) in nhỏ sát phía trên một dòng chữ Hán, dựa trên điểm ảnh.
///
/// Bộ nhận dạng chữ đọc sai chữ Hán khi có phiên âm dính ngay phía trên ("不是" thành "罘"), nhưng
/// đọc đúng khi phần phiên âm được xoá đi. Khung dòng do bộ nhận dạng trả về không đủ tin cậy để
/// biết phiên âm nằm ở đâu, nên vị trí được tìm bằng mật độ "mực" theo từng hàng điểm ảnh: phía
/// trên dải chữ chính có một dải thấp hơn hẳn (25–70% chiều cao), nét mảnh hơn, cách một khe hẹp.
enum RubyFinder {
    struct Found: Equatable {
        /// Vùng cần xoá (toạ độ pixel): dải phiên âm và khe hở tới dải chữ chính.
        let ruby: CGRect
        /// Hàng điểm ảnh đầu và cuối của dải chữ chính.
        let mainTop: Int
        let mainBottom: Int
        /// Màu nền quanh vùng đó (dùng để tô khi xoá).
        let background: RGB
    }

    /// Điểm ảnh lệch màu nền quá mức này (theo kênh lệch nhiều nhất) được coi là nét chữ.
    private static let inkThreshold = 60
    private static let minRatio: CGFloat = 0.25
    private static let maxRatio: CGFloat = 0.7
    private static let maxGap: CGFloat = 0.3
    private static let maxStrokeRatio: CGFloat = 0.85

    /// Ghi lại từng bước phân tích (chỉ dùng khi dò lỗi).
    static var trace: ((String) -> Void)?

    /// Kết quả phân tích một cửa sổ ngang của dòng.
    private struct Window {
        let left: Int
        let right: Int
        let top: Int
        let mainTop: Int
        let mainBottom: Int
        let background: RGB
    }

    /// Tìm phiên âm phía trên dòng chữ có khung `line` (khung có thể đã gồm cả phần phiên âm).
    /// Dòng dài được xét theo từng cửa sổ ngang rộng khoảng hai chữ, vì cùng một "dòng" của bộ
    /// nhận dạng có thể chứa cả cột số thứ tự hay ô chữ khác không có phiên âm.
    static func find(in pixels: PixelBuffer, line: CGRect) -> [Found] {
        let bx0 = max(0, Int(line.minX.rounded(.down)))
        let bx1 = min(pixels.width, Int(line.maxX.rounded(.up)))
        let h = line.height
        guard bx1 - bx0 >= 8, h >= 8 else { return [] }
        let windowWidth = max(48, Int(1.6 * h))
        let stride = max(8, windowWidth / 4)
        var hits: [Window] = []
        var analyzed = 0
        if bx1 - bx0 <= windowWidth {
            analyzed = 1
            if let w = analyze(pixels, bx0, bx1, line) { hits.append(w) }
        } else {
            var wx = bx0
            while true {
                let x1 = min(bx1, wx + windowWidth)
                analyzed += 1
                if let w = analyze(pixels, max(bx0, x1 - windowWidth), x1, line) { hits.append(w) }
                if x1 >= bx1 { break }
                wx += stride
            }
        }
        if hits.isEmpty { return [] }

        // Gom các cửa sổ cho cùng một dải chữ chính; cửa sổ lẻ loi (lệch hẳn) thì bỏ.
        func sameMain(_ a: Window, _ b: Window) -> Bool {
            let hM = CGFloat(a.mainBottom - a.mainTop + 1)
            return CGFloat(abs(a.mainTop - b.mainTop)) <= max(3, 0.08 * hM)
                && CGFloat(abs(a.mainBottom - b.mainBottom)) <= max(6, 0.12 * hM)
        }
        var clusters: [[Window]] = []
        for w in hits {
            if let i = clusters.firstIndex(where: { sameMain($0[0], w) }) {
                clusters[i].append(w)
            } else {
                clusters.append([w])
            }
        }
        let needed = min(2, analyzed)
        var out: [Found] = []
        for cluster in clusters where cluster.count >= needed {
            let mainTop = cluster.map { $0.mainTop }.min() ?? 0
            let mainBottom = cluster.map { $0.mainBottom }.max() ?? 0
            let pad = max(2, Int(0.1 * CGFloat(mainBottom - mainTop + 1)))
            // Nối các khoảng ngang liền nhau; phiên âm của hai cụm chữ cách xa nhau thì xoá riêng
            let sorted = cluster.sorted { $0.left < $1.left }
            var spans: [(left: Int, right: Int, top: Int)] = []
            for w in sorted {
                if let last = spans.last, w.left <= last.right + (mainBottom - mainTop + 1) / 2 {
                    spans[spans.count - 1] = (last.left, max(last.right, w.right), min(last.top, w.top))
                } else {
                    spans.append((w.left, w.right, w.top))
                }
            }
            for s in spans {
                let top = max(0, s.top - 1)
                let left = max(0, s.left - pad)
                let right = min(pixels.width, s.right + 1 + pad)
                if mainTop <= top || right <= left { continue }
                out.append(Found(
                    ruby: CGRect(x: left, y: top, width: right - left, height: mainTop - top),
                    mainTop: mainTop, mainBottom: mainBottom, background: cluster[0].background))
            }
        }
        return out
    }

    /// Xét các cột [x0, x1) quanh dòng: trả về vị trí phiên âm nếu có.
    private static func analyze(_ px: PixelBuffer, _ x0: Int, _ x1: Int, _ line: CGRect) -> Window? {
        let y = line.minY
        let h = line.height
        let yTop = max(0, Int((y - 0.8 * h).rounded(.down)))
        let yBottom = min(px.height, Int((y + 1.15 * h).rounded(.up)))
        let w = x1 - x0
        let rows = yBottom - yTop
        guard w >= 8, rows >= 12 else { return nil }
        guard let bg = px.dominantColor(in: CGRect(x: x0, y: yTop, width: w, height: rows)) else { return nil }

        // Mật độ mực theo hàng, số đoạn mực theo hàng (để ước lượng độ dày nét) và cột có mực
        var profile = [Int](repeating: 0, count: rows)
        var segments = [Int](repeating: 0, count: rows)
        var firstCol = [Int](repeating: w, count: rows)
        var lastCol = [Int](repeating: -1, count: rows)
        let data = px.data
        for r in 0..<rows {
            var o = (yTop + r) * px.bytesPerRow + x0 * 4
            var n = 0
            var runs = 0
            var prev = false
            for c in 0..<w {
                var isInk = false
                if o + 2 < data.count {
                    let d = max(abs(Int(data[o]) - bg.r), abs(Int(data[o + 1]) - bg.g), abs(Int(data[o + 2]) - bg.b))
                    isInk = d > inkThreshold
                }
                if isInk {
                    n += 1
                    if !prev { runs += 1 }
                    if c < firstCol[r] { firstCol[r] = c }
                    lastCol[r] = c
                }
                prev = isInk
                o += 4
            }
            profile[r] = n
            segments[r] = runs
        }
        /// Độ dày nét trung bình của các hàng [r0, r1]: số điểm mực chia cho số đoạn mực.
        func stroke(_ r0: Int, _ r1: Int) -> CGFloat {
            var total = 0
            var runs = 0
            for r in r0...r1 {
                total += profile[r]
                runs += segments[r]
            }
            return runs == 0 ? 0 : CGFloat(total) / CGFloat(runs)
        }

        // Các dải hàng có mực; dải dính (nét thấp của phiên âm chạm chữ Hán) tách tại chỗ trũng
        let eps = 1 + w / 400
        var bands: [Band] = []
        var start: Int?
        for r in 0...rows {
            let on = r < rows && profile[r] >= eps
            if on, start == nil { start = r }
            if !on, let s = start {
                bands.append(contentsOf: splitValley(profile, s, r - 1, stroke))
                start = nil
            }
        }
        if bands.isEmpty { return nil }

        // Dải chữ chính: dải cao nhất chồng lên phần dưới của khung dòng, gộp thêm các dải sát nó
        // (chữ có khe ngang như "是" bị chia làm hai dải). Không gộp qua chỗ trũng vừa tách.
        let zoneTop = y + 0.4 * h - CGFloat(yTop)
        let zoneBottom = y + 0.9 * h - CGFloat(yTop)
        var tallest: Int?
        for i in bands.indices {
            let b = bands[i]
            if min(CGFloat(b.e + 1), zoneBottom) - max(CGFloat(b.s), zoneTop) <= 0 { continue }
            if let t = tallest, bands[t].e - bands[t].s >= b.e - b.s { continue }
            tallest = i
        }
        guard let core = tallest else { return nil }
        var first = core
        while first >= 1, !bands[first].splitAbove, bands[first].s - bands[first - 1].e - 1 <= 2 { first -= 1 }
        var last = core
        while last + 1 < bands.count, !bands[last + 1].splitAbove, bands[last + 1].s - bands[last].e - 1 <= 2 { last += 1 }
        guard first >= 1 else { return nil }
        let ms = bands[first].s
        let me = bands[last].e
        let hM = CGFloat(me - ms + 1)

        // Dải phía trên; gộp các dải nhỏ sát trên nó (dấu thanh, chấm chữ i)
        var k = first - 1
        var us = bands[k].s
        let ue = bands[k].e
        while k >= 1 {
            let above = bands[k - 1]
            let hCur = ue - us + 1
            if CGFloat(us - above.e - 1) <= max(2, 0.12 * CGFloat(hCur)), above.e - above.s + 1 <= hCur {
                us = above.s
                k -= 1
            } else {
                break
            }
        }
        let hU = CGFloat(ue - us + 1)
        let gap = CGFloat(ms - ue - 1)
        let ratio = hU / hM
        trace?("cửa sổ \(x0)-\(x1): chính \(yTop + ms)-\(yTop + me), trên \(yTop + us)-\(yTop + ue), khe \(Int(gap)), tỉ lệ \(ratio)")
        if ratio < minRatio || ratio > maxRatio { return nil }
        if gap > maxGap * hM { return nil }
        // Bị cắt ở mép trên vùng xét: có thể là đuôi của dòng chữ phía trên
        if us == 0, yTop > 0 { return nil }
        // Phải gần chữ chính hơn là gần dòng chữ phía trên
        if k >= 1 {
            let above = bands[k - 1]
            if CGFloat(above.e - above.s + 1) >= 0.5 * hU, CGFloat(us - above.e - 1) < gap + 2 { return nil }
        }
        var inkU = 0
        for r in us...ue { inkU += profile[r] }
        var inkM = 0
        for r in ms...me { inkM += profile[r] }
        if CGFloat(inkU) < 0.05 * CGFloat(inkM) { return nil }
        // Phiên âm in nhỏ nên nét mảnh hơn chữ chính; phần trên của chính chữ Hán ("吕") thì không
        let strokeU = stroke(us, ue)
        let strokeM = stroke(ms, me)
        if strokeM <= 0 || strokeU > maxStrokeRatio * strokeM { return nil }

        var minCol = w
        var maxCol = -1
        for r in us...ue where lastCol[r] >= 0 {
            minCol = min(minCol, firstCol[r])
            maxCol = max(maxCol, lastCol[r])
        }
        if maxCol < minCol { return nil }
        return Window(left: x0 + minCol, right: x0 + maxCol, top: yTop + us,
                      mainTop: yTop + ms, mainBottom: yTop + me, background: bg)
    }

    /// Một dải hàng liên tiếp có mực. `splitAbove`: ranh giới phía trên là chỗ trũng vừa tách.
    private struct Band {
        var s: Int
        var e: Int
        var splitAbove = false
    }

    /// Tách dải [a, b] (phiên âm dính vào chữ chính qua nét thấp của "y", "g") tại một chỗ trũng ở
    /// nửa trên, nếu phần trên trông như phiên âm: thấp hơn hẳn phần dưới và nét mảnh hơn. Chỗ
    /// trũng nằm trong chính chữ Hán ("沒", "是") không thoả điều kiện đó nên dải được giữ nguyên.
    private static func splitValley(_ p: [Int], _ a: Int, _ b: Int, _ stroke: (Int, Int) -> CGFloat) -> [Band] {
        let whole = [Band(s: a, e: b)]
        let length = b - a + 1
        if length < 12 { return whole }
        let lo = a + Int(0.2 * Double(length))
        let hi = a + Int(0.55 * Double(length))
        if hi <= lo { return whole }
        // Xét các hàng trũng theo thứ tự thưa mực dần
        let candidates = (lo...hi).sorted { p[$0] != p[$1] ? p[$0] < p[$1] : $0 < $1 }
        var tried = 0
        for v in candidates {
            tried += 1
            if tried > 6 { break }
            let m = p[v]
            let limit = 1.5 * Double(m) + 1
            var s = v
            while s - 1 > a, Double(p[s - 1]) <= limit { s -= 1 }
            var e = v
            while e + 1 < b, Double(p[e + 1]) <= limit { e += 1 }
            let upper = Array(p[a..<s])
            let lower = Array(p[(e + 1)...b])
            if upper.count < 4 || lower.count < 8 { continue }
            if Double(m) > 0.25 * median(lower) || Double(m) > 0.35 * median(upper) { continue }
            let ratio = CGFloat(upper.count) / CGFloat(lower.count)
            if ratio < minRatio || ratio > maxRatio { continue }
            let strokeLower = stroke(e + 1, b)
            if strokeLower <= 0 || stroke(a, s - 1) > maxStrokeRatio * strokeLower { continue }
            return [Band(s: a, e: s - 1), Band(s: e + 1, e: b, splitAbove: true)]
        }
        return whole
    }

    private static func median(_ values: [Int]) -> Double {
        if values.isEmpty { return 0 }
        let s = values.sorted()
        let n = s.count
        return n % 2 == 1 ? Double(s[n / 2]) : Double(s[n / 2 - 1] + s[n / 2]) / 2
    }

}
