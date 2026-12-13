import Foundation

/// Ghép các dòng OCR thành đoạn văn trước khi dịch.
///
/// Nếu dịch từng dòng riêng lẻ, câu bị cắt giữa chừng nên máy dịch mất ngữ cảnh. Ghép lại thành
/// đoạn hoàn chỉnh thì bản dịch mạch lạc hơn.
///
/// Quy tắc ghép dòng B vào đoạn có dòng cuối A (A nằm ngay trên B):
/// - cỡ chữ gần bằng nhau (chiều cao khung dòng lệch không quá 50%);
/// - khoảng cách dọc nhỏ (≤ 0,8 chiều cao dòng) – khoảng cách lớn là đoạn khác/phần tử khác;
/// - cùng lề trái, hoặc chồng nhau theo chiều ngang (chữ căn giữa);
/// - không phải chỗ ngắt câu thật: A kết thúc bằng dấu câu và B bắt đầu bằng chữ hoa/chữ số,
///   hoặc A ngắn hơn hẳn bề rộng cột mà B bắt đầu bằng một từ viết hoa chữ đầu (tiêu đề, dòng
///   xuống hàng chủ động). Từ hoa sai kiểu OCR như "SOciaux" không tính là đầu câu.
enum ParagraphBuilder {
    // Khung OCR của dòng không có nét thấp (g, p, q, y) thấp hơn ~25-30% dòng có nét thấp,
    // nên so sánh với dòng cao hơn và cho phép chênh lệch tới 50%.
    private static let heightRatio: CGFloat = 1.5
    private static let maxGap: CGFloat = 0.8
    private static let minGap: CGFloat = -0.5
    private static let shortLine: CGFloat = 0.8
    static let terminal: Set<Character> = Set(".!?…:;。！？")
    static let trailing: Set<Character> = Set("\"'”’»)]—–- ")
    static let leading: Set<Character> = Set("\"'“‘«([ ")
    private static let bullets: Set<Character> = Set("•·▪●◦■□►▶✓✔☐☑")

    /// Đoạn đang ghép: chỉ số các dòng (trong mảng đã sắp xếp) và khung bao.
    private struct Para {
        var lineIndices: [Int]
        var left: CGFloat
        var top: CGFloat
        var right: CGFloat
        var bottom: CGFloat

        init(_ index: Int, _ first: TextLine) {
            lineIndices = [index]
            left = first.left
            top = first.top
            right = first.right
            bottom = first.bottom
        }

        mutating func add(_ index: Int, _ l: TextLine) {
            lineIndices.append(index)
            left = min(left, l.left)
            top = min(top, l.top)
            right = max(right, l.right)
            bottom = max(bottom, l.bottom)
        }
    }

    /// - Parameter canJoin: điều kiện bổ sung để ghép hai dòng liền nhau (ví dụ cùng màu nền, màu
    ///   chữ); nil = chỉ dùng các quy tắc hình học và dấu câu.
    static func build(_ input: [TextLine], canJoin: ((TextLine, TextLine) -> Bool)? = nil) -> [Paragraph] {
        let all = input.filter { !$0.text.isBlank && $0.height > 0 && $0.width > 0 }
        // Phiên âm nhỏ phía trên chữ Hán (pinyin/furigana): không dịch
        let kept = all.indices.filter { !isRuby($0, all) }.map { all[$0] }
        let lines = stableSorted(kept) { ($0.top, $0.left) }
        // Ô của bảng/danh sách: mỗi hàng là một mục riêng, không ghép theo chiều dọc
        let cell = lines.indices.map { isCell($0, lines) }
        var paras: [Para] = []
        for (li, line) in lines.enumerated() {
            var best: Int?
            var bestGap = CGFloat.greatestFiniteMagnitude
            for (pi, p) in paras.enumerated() {
                let prevIndex = p.lineIndices[p.lineIndices.count - 1]
                let prev = lines[prevIndex]
                let hMin = min(line.height, prev.height)
                let hMax = max(line.height, prev.height)
                if hMax / hMin > heightRatio { continue }
                let gap = line.top - prev.bottom
                if gap < minGap * hMin || gap > maxGap * hMax { continue }
                let overlap = min(line.right, p.right) - max(line.left, p.left)
                let aligned = abs(line.left - p.left) <= hMin
                    || overlap >= 0.6 * min(line.width, p.right - p.left)
                if !aligned { continue }
                if isHardBreak(prev, line, lines) { continue }
                if let canJoin = canJoin, !canJoin(prev, line) { continue }
                if cell[prevIndex] || (cell[li] && !isContinuation(prev, line)) { continue }
                if gap < bestGap {
                    best = pi
                    bestGap = gap
                }
            }
            if let b = best {
                paras[b].add(li, line)
            } else {
                paras.append(Para(li, line))
            }
        }
        let out = paras.map { p -> Paragraph in
            let text = fixOcrCase(joinLines(p.lineIndices.map { lines[$0].text }))
            let rect = CGRect(x: p.left, y: p.top, width: p.right - p.left, height: p.bottom - p.top)
            return Paragraph(text: text, rect: rect, lines: p.lineIndices.count)
        }
        return stableSorted(out) { ($0.top, $0.left) }
    }

    /// Sắp xếp ổn định theo (khoá 1, khoá 2).
    private static func stableSorted<T>(_ items: [T], by key: (T) -> (CGFloat, CGFloat)) -> [T] {
        return items.enumerated().sorted { a, b in
            let ka = key(a.element)
            let kb = key(b.element)
            if ka.0 != kb.0 { return ka.0 < kb.0 }
            if ka.1 != kb.1 { return ka.1 < kb.1 }
            return a.offset < b.offset
        }.map { $0.element }
    }

    /// Ô bảng/danh sách: dòng ngắn có "hàng xóm" cùng hàng (chữ khác nằm ngang hàng, cách một
    /// khoảng) – ví dụ bảng từ vựng "好的 | hảo tơ | Vâng!", thanh nút "Lưu | Chia sẻ".
    private static func isCell(_ index: Int, _ all: [TextLine]) -> Bool {
        let t = all[index]
        if !isShortItem(t.text) { return false }
        for (i, o) in all.enumerated() where i != index {
            let hMin = min(t.height, o.height)
            let hMax = max(t.height, o.height)
            let vOverlap = min(t.bottom, o.bottom) - max(t.top, o.top)
            let hGap = max(o.left - t.right, t.left - o.right)
            let centerDy = abs((t.top + t.bottom) - (o.top + o.bottom)) / 2
            if vOverlap >= 0.5 * hMin && hGap >= 0.6 * hMin && centerDy <= 0.4 * hMax { return true }
        }
        return false
    }

    private static func isShortItem(_ text: String) -> Bool {
        let t = text.trimmed
        let cjk = t.filter { $0.isCjk }.count
        if cjk > 0 { return cjk <= 6 }
        let words = t.split(whereSeparator: { $0.isWhitespace }).filter { w in w.contains { $0.isAlnum } }.count
        return words <= 3 && t.count <= 20
    }

    /// Dòng sau rõ ràng là phần tiếp của câu ở dòng trước (chữ La-tinh, chưa hết câu, chữ thường).
    private static func isContinuation(_ prev: TextLine, _ next: TextLine) -> Bool {
        if endsSentence(prev.text) { return false }
        guard let c = next.text.trimmingStart(leading).first else { return false }
        return c.isAlpha && c.isLower
    }

    /// Chữ giống phiên âm: toàn kana, hoặc toàn chữ thường La-tinh (pinyin).
    private static func looksLikeRuby(_ text: String) -> Bool {
        let letters = text.filter { $0.isAlpha }
        if letters.isEmpty { return false }
        let kanaOnly = letters.allSatisfy { $0.isKana }
        let pinyinLike = !letters.contains { $0.isUpper } && letters.allSatisfy { $0.isLatinLetter }
        return kanaOnly || pinyinLike
    }

    /// Phiên âm (ruby): dòng chữ thường La-tinh hoặc kana cỡ nhỏ nằm sát phía trên một dòng có chữ
    /// Hán và nằm gọn trong bề ngang của dòng đó – ví dụ pinyin "hǎo de" trên "好的".
    private static func isRuby(_ index: Int, _ all: [TextLine]) -> Bool {
        let t = all[index]
        if !looksLikeRuby(t.text) { return false }
        for (i, b) in all.enumerated() where i != index {
            guard b.text.contains(where: { $0.isHan }) else { continue }
            let d = b.top - t.bottom
            if t.height <= 0.75 * b.height
                && d >= -(0.3 * t.height) && d <= 0.6 * b.height
                && t.left >= b.left - b.height && t.right <= b.right + b.height {
                return true
            }
        }
        return false
    }

    /// Có phải chỗ bắt đầu câu/ý mới (không ghép) không.
    private static func isHardBreak(_ prev: TextLine, _ next: TextLine, _ all: [TextLine]) -> Bool {
        guard let c = next.text.trimmingStart(leading).first else { return false }
        if bullets.contains(c) { return true } // gạch đầu dòng
        if (c.isUpper || c.isDigit) && endsSentence(prev.text) { return true }
        // Dòng ngắn + từ viết hoa = xuống dòng chủ động. Chỉ đúng với chữ căn trái: chữ căn giữa
        // có độ dài dòng thay đổi theo thiết kế ("...звонок. Жанна / Болотова" là một họ tên).
        if isCentered(prev, next) { return false }
        if startsTitleWord(next.text) && prev.width < shortLine * columnWidth(prev, all) { return true }
        return false
    }

    /// Hai dòng căn giữa: tâm thẳng hàng nhưng lề trái lệch nhau.
    private static func isCentered(_ a: TextLine, _ b: TextLine) -> Bool {
        let h = max(a.height, b.height)
        let centerDiff = abs((a.left + a.right) - (b.left + b.right)) / 2
        return centerDiff <= h && abs(a.left - b.left) > h
    }

    /// Từ đầu tiên viết hoa chữ cái đầu và chữ thường phía sau ("Situation", "En", "A").
    private static func startsTitleWord(_ text: String) -> Bool {
        let word = Array(text.trimmingStart(leading).prefix { $0.isAlpha })
        guard let first = word.first, first.isUpper else { return false }
        return word.count == 1 || word[1].isLower
    }

    private static let ocrCaseRegex = try! NSRegularExpression(
        pattern: "(?<!\\p{L})(\\p{Lu})(\\p{Lu})(\\p{Ll}{2,})(?!\\p{L})")

    /// Sửa lỗi hoa/thường kiểu OCR: "SOciaux" -> "sociaux" (giữa câu) / "Sociaux" (đầu câu).
    /// Chỉ áp dụng cho từ có đúng 2 chữ hoa đầu rồi toàn chữ thường.
    static func fixOcrCase(_ text: String) -> String {
        let ns = NSString(string: text)
        let matches = ocrCaseRegex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        if matches.isEmpty { return text }
        var out = ""
        var pos = 0
        for m in matches {
            out += ns.substring(with: NSRange(location: pos, length: m.range.location - pos))
            let before = ns.substring(to: m.range.location).trimmingEnd(trailing)
            let sentenceStart = before.last.map { terminal.contains($0) } ?? true
            let g1 = ns.substring(with: m.range(at: 1))
            let g2 = ns.substring(with: m.range(at: 2))
            let g3 = ns.substring(with: m.range(at: 3))
            out += (sentenceStart ? g1 : g1.lowercased()) + g2.lowercased() + g3
            pos = m.range.location + m.range.length
        }
        out += ns.substring(from: pos)
        return out
    }

    /// Bề rộng lớn nhất của các dòng cùng cột (cùng lề trái, cỡ chữ tương tự).
    private static func columnWidth(_ line: TextLine, _ all: [TextLine]) -> CGFloat {
        var w = line.width
        for o in all {
            if abs(o.left - line.left) > line.height { continue }
            let r = o.height / line.height
            if r < 1 / heightRatio || r > heightRatio { continue }
            w = max(w, o.width)
        }
        return w
    }

    static func endsSentence(_ text: String) -> Bool {
        guard let last = text.trimmingEnd(trailing).last else { return false }
        return terminal.contains(last)
    }

    /// Nối các dòng: bỏ gạch nối cuối dòng, không chèn dấu cách giữa chữ CJK.
    static func joinLines(_ lines: [String]) -> String {
        var sb: [Character] = []
        for raw in lines {
            let t = Array(raw.trimmed)
            guard let head = t.first else { continue }
            guard let last = sb.last else {
                sb.append(contentsOf: t)
                continue
            }
            let hyphen = last == "-" && sb.count > 1 && sb[sb.count - 2].isAlpha && head.isAlpha
            if hyphen && head.isLower {
                // "transla-" + "tion" -> "translation"
                sb.removeLast()
            } else if hyphen {
                // "Jean-" + "Pierre" -> "Jean-Pierre"
            } else if last.isCjk || head.isCjk {
                // chữ CJK: không có dấu cách
            } else {
                sb.append(" ")
            }
            sb.append(contentsOf: t)
        }
        return String(sb)
    }

    /// Dựng lại các dòng từ từng từ (element) của OCR: gom các từ cùng hàng, rồi tách hàng tại khoảng
    /// trống lớn (ranh giới cột/ô bảng). Bộ nhận dạng có lúc gộp nhiều ô của một bảng thành một
    /// "dòng" ("4。不對 pútuay Khong"), nên không thể tin hẳn cách chia dòng của nó.
    static func groupRows(_ elements: [TextLine]) -> [TextLine] {
        let filtered = elements.filter { !$0.text.isBlank && $0.height > 0 && $0.width > 0 }
        let els = stableSorted(filtered) { (($0.top + $0.bottom) / 2, $0.left) }
        var rows: [[TextLine]] = []
        for e in els {
            var found: Int?
            var k = rows.count - 1
            while k >= 0 && k >= rows.count - 6 {
                if sameRow(rows[k], e) {
                    found = k
                    break
                }
                k -= 1
            }
            if let f = found {
                rows[f].append(e)
            } else {
                rows.append([e])
            }
        }
        var out: [TextLine] = []
        for row in rows {
            let sorted = stableSorted(row) { ($0.left, 0) }
            var seg = [sorted[0]]
            for i in 1..<sorted.count {
                let a = sorted[i - 1]
                let b = sorted[i]
                let gap = b.left - a.right
                let h = max(a.height, b.height)
                // Đổi bộ chữ (Hán <-> La-tinh) kèm khoảng trống: sang ô khác của bảng
                let scriptChange = (a.text.last?.isCjk ?? false) != (b.text.first?.isCjk ?? false)
                if gap > 0.9 * h || (scriptChange && gap > 0.4 * h) {
                    out.append(mergeSegment(seg))
                    seg = [b]
                } else {
                    seg.append(b)
                }
            }
            out.append(mergeSegment(seg))
        }
        return out
    }

    private static func sameRow(_ row: [TextLine], _ e: TextLine) -> Bool {
        let hs = row.map { $0.height }.sorted()
        let h = hs[hs.count / 2]
        let cy = row.map { ($0.top + $0.bottom) / 2 }.sorted()[row.count / 2]
        let ecy = (e.top + e.bottom) / 2
        if abs(ecy - cy) > 0.5 * max(h, e.height) { return false }
        let top = row.map { $0.top }.min() ?? e.top
        let bottom = row.map { $0.bottom }.max() ?? e.bottom
        return min(bottom, e.bottom) - max(top, e.top) >= 0.5 * min(h, e.height)
    }

    private static func mergeSegment(_ seg: [TextLine]) -> TextLine {
        var rect = seg[0].rect
        for s in seg.dropFirst() { rect = rect.union(s.rect) }
        return TextLine(joinWords(seg.map { $0.text }), rect)
    }

    /// Nối các từ cùng dòng: có dấu cách, trừ giữa các chữ CJK.
    static func joinWords(_ words: [String]) -> String {
        var sb: [Character] = []
        for w in words {
            let t = Array(w.trimmed)
            guard let head = t.first else { continue }
            if let last = sb.last, !last.isCjk, !head.isCjk { sb.append(" ") }
            sb.append(contentsOf: t)
        }
        return String(sb)
    }

    /// Bỏ phiên âm (pinyin/furigana) ở mức từng từ: từ chữ thường La-tinh hoặc kana, nhỏ hơn hẳn,
    /// nằm sát ngay trên một chữ Hán và chồng lên nó theo chiều ngang.
    static func removeRuby(_ elements: [TextLine], hanBoxes: [TextLine]) -> [TextLine] {
        if hanBoxes.isEmpty { return elements }
        return elements.filter { e in
            if !looksLikeRuby(e.text) { return true }
            let isRuby = hanBoxes.contains { b in
                let ov = min(e.right, b.right) - max(e.left, b.left)
                let d = b.top - e.bottom
                return e.height <= 0.75 * b.height
                    && d >= -(0.5 * e.height) && d <= 0.8 * b.height
                    && ov >= 0.3 * e.width
            }
            return !isRuby
        }
    }

    static func hasHan(_ text: String) -> Bool { text.contains { $0.isHan } }

    /// Tách một dòng trộn chữ CJK với chữ La-tinh ("1。好的hao to") thành các mảnh cùng bộ chữ.
    /// Vị trí từng mảnh được ước lượng theo độ rộng ký tự (chữ CJK ≈ 1 em, chữ La-tinh ≈ 0,55 em),
    /// dùng khi bộ nhận dạng không cho biết khung của từng ký tự.
    static func splitByScript(_ line: TextLine) -> [TextLine] {
        let text = line.text
        let hasCjkLetter = text.contains { $0.isAlpha && $0.isCjk }
        let hasOtherLetter = text.contains { $0.isAlpha && !$0.isCjk }
        if !hasCjkLetter || !hasOtherLetter { return [line] }
        func weight(_ c: Character) -> CGFloat {
            if c.isCjk { return 1 }
            if c.isWhitespace { return 0.3 }
            return 0.55
        }
        let total = text.reduce(CGFloat(0)) { $0 + weight($1) }
        let scale = line.width / total
        var out: [TextLine] = []
        var sb = ""
        var cls: Bool?
        var start: CGFloat = 0
        var x: CGFloat = 0
        func flush(_ end: CGFloat) {
            let t = sb.trimmed
            if !t.isEmpty {
                out.append(TextLine(t, line.left + start * scale, line.top, line.left + end * scale, line.bottom))
            }
            sb = ""
            start = end
        }
        for c in text {
            let k: Bool? = c.isAlpha ? c.isCjk : nil
            if let k = k, let current = cls, k != current { flush(x) }
            if let k = k { cls = k }
            sb.append(c)
            x += weight(c)
        }
        flush(x)
        return out
    }

    /// Có nội dung đáng dịch: ít nhất 2 chữ cái liền nhau hoặc một chữ CJK.
    static func isTranslatable(_ text: String) -> Bool {
        var run = 0
        for ch in text {
            if ch.isCjk && ch.isAlpha { return true } // chữ CJK (không tính dấu câu 。、)
            run = ch.isAlpha ? run + 1 : 0
            if run >= 2 { return true }
        }
        return false
    }
}
