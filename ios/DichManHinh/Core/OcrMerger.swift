import Foundation

/// Một từ (cụm ký tự liền nhau cùng loại) trong dòng OCR, kèm khung trên ảnh.
struct OcrToken: Equatable {
    var text: String
    var rect: CGRect
}

/// Một dòng do bộ nhận dạng chữ trả về (toạ độ pixel, gốc ở góc trên-trái).
struct OcrLine: Equatable {
    var text: String
    var rect: CGRect
    var confidence: Float = 1
    var tokens: [OcrToken] = []
}

/// Hợp nhất kết quả của các lượt nhận dạng thành danh sách dòng cho `ParagraphBuilder`.
///
/// Lượt "tự nhận diện" đọc tốt chữ La-tinh (có dấu tiếng Việt), chữ Kirin... nhưng đọc chữ Hán
/// kém; lượt chuyên chữ Hán/Nhật/Hàn đọc đúng chữ Hán nhưng làm mất dấu tiếng Việt và hay gộp cả
/// hàng của bảng thành một dòng ("5。沒有 may dau"). Vì vậy: phần chữ CJK lấy từ lượt chuyên, phần
/// còn lại lấy từ lượt tự nhận diện, ghép ở mức từng từ theo vị trí.
enum OcrMerger {
    private enum Kind {
        /// Chữ Hán, kana, hangul.
        case cjk
        /// Chữ cái của hệ chữ khác (La-tinh, Kirin...).
        case letter
        /// Chữ số, dấu câu, ký hiệu.
        case neutral
    }

    static func isCjkLetter(_ c: Character) -> Bool { c.isHan || c.isKana || c.isHangul }

    static func hasCjkLetter(_ text: String) -> Bool { text.contains { isCjkLetter($0) } }

    private static func kind(_ c: Character) -> Kind {
        if isCjkLetter(c) { return .cjk }
        return c.isAlpha ? .letter : .neutral
    }

    private static func cjkCount(_ text: String) -> Int { text.filter { isCjkLetter($0) }.count }

    private static func otherLetterCount(_ text: String) -> Int { text.filter { $0.isAlpha && !isCjkLetter($0) }.count }

    // MARK: - Tách từ và khung của từ

    /// Chia chuỗi thành các từ: theo khoảng trắng, và ngay trong một cụm liền nhau thì tách ở chỗ
    /// đổi giữa chữ CJK với chữ khác / chữ số, dấu câu ("5。沒有" -> "5。", "沒有"; "不用pu" -> "不用", "pu").
    static func tokenRanges(_ text: String) -> [Range<String.Index>] {
        var out: [Range<String.Index>] = []
        var start: String.Index?
        var prev: Kind?
        var i = text.startIndex
        while i < text.endIndex {
            let c = text[i]
            if c.isWhitespace {
                if let s = start { out.append(s..<i) }
                start = nil
                prev = nil
            } else {
                let k = kind(c)
                if let s = start, let p = prev, p != k, p == .cjk || k == .cjk {
                    out.append(s..<i)
                    start = i
                } else if start == nil {
                    start = i
                }
                prev = k
            }
            i = text.index(after: i)
        }
        if let s = start { out.append(s..<text.endIndex) }
        return out
    }

    /// Độ rộng ước lượng của một ký tự (tính theo em): chữ CJK ≈ 1, chữ khác ≈ 0,55.
    private static func weight(_ c: Character) -> CGFloat {
        if c.isCjk { return 1 }
        if c.isWhitespace { return 0.3 }
        return 0.55
    }

    /// Ước lượng khung của từng từ theo độ rộng ký tự, khi bộ nhận dạng không cho khung riêng.
    static func estimatedRects(_ text: String, _ ranges: [Range<String.Index>], in line: CGRect) -> [CGRect] {
        let total = text.reduce(CGFloat(0)) { $0 + weight($1) }
        guard total > 0 else { return ranges.map { _ in line } }
        let scale = line.width / total
        return ranges.map { r in
            let before = text[text.startIndex..<r.lowerBound].reduce(CGFloat(0)) { $0 + weight($1) }
            let own = text[r].reduce(CGFloat(0)) { $0 + weight($1) }
            return CGRect(x: line.minX + before * scale, y: line.minY, width: own * scale, height: line.height)
        }
    }

    /// Hoàn thiện khung từng từ từ khung thô của bộ nhận dạng (`raw`, có thể thiếu).
    /// Bộ nhận dạng có lúc chỉ cho khung tới mức "cụm liền nhau": các từ liên tiếp nhận cùng một
    /// khung thì chia khung đó theo độ rộng ký tự. Thiếu khung thì ước lượng trên cả dòng.
    static func tokens(_ text: String, _ ranges: [Range<String.Index>], raw: [CGRect?], line: CGRect) -> [OcrToken] {
        if ranges.isEmpty { return [] }
        let texts = ranges.map { String(text[$0]) }
        guard raw.count == ranges.count, !raw.contains(where: { $0 == nil }) else {
            let est = estimatedRects(text, ranges, in: line)
            return texts.indices.map { OcrToken(text: texts[$0], rect: est[$0]) }
        }
        let rects = raw.map { $0 ?? line }
        var out: [OcrToken] = []
        var i = 0
        while i < ranges.count {
            var j = i
            while j + 1 < ranges.count, sameRect(rects[j + 1], rects[i]) { j += 1 }
            if j == i {
                out.append(OcrToken(text: texts[i], rect: rects[i]))
            } else {
                // Chia khung chung cho các từ i...j
                let weights = (i...j).map { k in texts[k].reduce(CGFloat(0)) { $0 + weight($1) } }
                let total = weights.reduce(0, +)
                var x = rects[i].minX
                for (n, k) in (i...j).enumerated() {
                    let wd = total > 0 ? rects[i].width * weights[n] / total : rects[i].width / CGFloat(j - i + 1)
                    out.append(OcrToken(text: texts[k], rect: CGRect(x: x, y: rects[i].minY, width: wd, height: rects[i].height)))
                    x += wd
                }
            }
            i = j + 1
        }
        return out
    }

    private static func sameRect(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) <= 1 && abs(a.maxX - b.maxX) <= 1 && abs(a.minY - b.minY) <= 1 && abs(a.maxY - b.maxY) <= 1
    }

    // MARK: - Hợp nhất

    /// - Parameters:
    ///   - base: lượt tự nhận diện (hoặc lượt theo ngôn ngữ người dùng chọn).
    ///   - cjk: lượt chuyên chữ Hán/Nhật/Hàn (nil nếu không chạy).
    ///   - ruby: các vùng phiên âm đã xoá trước khi chạy lượt CJK; chữ của lượt `base` nằm trong
    ///     các vùng này là phiên âm nên bỏ.
    ///   - probe: tra màu nền/màu chữ trên ảnh (nil = chỉ xét hình học).
    static func merge(base: [OcrLine], cjk: [OcrLine]?, ruby: [CGRect] = [], probe: StyleProbe? = nil) -> [TextLine] {
        var pieces: [TextLine] = []
        var cjkPieces: [TextLine] = []
        if let cjk = cjk {
            for line in cjk { cjkPieces.append(contentsOf: cjkSegments(of: line)) }
        }
        // Khung từng từ của bộ nhận dạng chỉ là ước lượng (lệch tới nửa chữ): thu về sát nét chữ
        // thật trên ảnh, để khung đoạn chữ Hán không lấn sang số thứ tự hay ô bên cạnh.
        var covered = cjkPieces.map { $0.rect }
        if let probe = probe {
            for i in cjkPieces.indices {
                let glyphs = cjkPieces[i].text.filter { !$0.isWhitespace }.count
                if let tight = probe.inkBounds(cjkPieces[i].rect, glyphs: glyphs) {
                    cjkPieces[i] = TextLine(cjkPieces[i].text, tight)
                    covered.append(tight)
                }
            }
        }
        pieces.append(contentsOf: cjkPieces)
        for line in base {
            pieces.append(contentsOf: remainder(of: line, covered: covered, ruby: ruby))
        }
        return joinRows(pieces, probe: probe)
    }

    /// Các từ của dòng; dòng không có thông tin từng từ thì ước lượng.
    private static func tokensOf(_ line: OcrLine) -> [OcrToken] {
        if !line.tokens.isEmpty { return line.tokens }
        let ranges = tokenRanges(line.text)
        let est = estimatedRects(line.text, ranges, in: line.rect)
        return ranges.indices.map { OcrToken(text: String(line.text[ranges[$0]]), rect: est[$0]) }
    }

    /// Cắt dãy từ của một dòng thành các mảnh tại khoảng trống lớn (ranh giới ô/cột của bảng) và
    /// tại chỗ số thứ tự, dấu câu đứng tách khỏi chữ CJK ("1。  好的").
    private static func cells(_ tokens: [OcrToken], lineHeight: CGFloat) -> [[OcrToken]] {
        var out: [[OcrToken]] = []
        var cur: [OcrToken] = []
        for t in tokens {
            if let last = cur.last {
                let gap = t.rect.minX - last.rect.maxX
                let h = max(lineHeight, 1)
                let lastCjk = hasCjkLetter(last.text)
                let thisCjk = hasCjkLetter(t.text)
                let lastNeutral = !last.text.contains { $0.isAlpha }
                let thisNeutral = !t.text.contains { $0.isAlpha }
                let marker = (lastCjk && thisNeutral) || (lastNeutral && thisCjk)
                if gap > 0.9 * h || (marker && gap > 0.4 * h) {
                    out.append(cur)
                    cur = []
                }
            }
            cur.append(t)
        }
        if !cur.isEmpty { out.append(cur) }
        return out
    }

    private static let markerEnd: Set<Character> = Set(".。、)）°．:：")
    private static let markerOpen: Set<Character> = Set("(（")
    private static let bulletMarks: Set<Character> = Set("•·●○◎◦■□◆◇▪▫▶►★☆※*°-–—")

    /// Số thứ tự / dấu đầu mục đứng trước nội dung: "1。", "12.", "(3)", "④", "a)", "•", "◎°" (số
    /// thứ tự bị đọc nhầm). Số thuộc về câu thì không tính: "2024", "3.5", "10:30".
    static func isListMarker(_ token: String) -> Bool {
        let chars = Array(token)
        if chars.isEmpty || chars.contains(where: { isCjkLetter($0) || $0.isWhitespace }) { return false }
        let letters = chars.filter { $0.isAlpha }.count
        let digits = chars.filter { $0.isDigit }.count
        if letters == 0 && digits == 0 {
            // Số trong vòng tròn, trong ngoặc (①, ⑴): một ký tự là đủ
            if chars.count == 1, isEnclosedNumber(chars[0]) { return true }
            // Chỉ gồm ký hiệu: phải có dấu đầu mục và không phải ngoặc/nháy mở câu
            return chars.contains { bulletMarks.contains($0) } && !chars.contains { leadingQuotes.contains($0) }
        }
        var body = chars[...]
        if let f = body.first, markerOpen.contains(f) { body = body.dropFirst() }
        var closers = 0
        while let l = body.last, markerEnd.contains(l) {
            body = body.dropLast()
            closers += 1
        }
        if closers == 0 || body.isEmpty { return false }
        if body.allSatisfy({ $0.isDigit }) { return body.count <= 3 }
        guard body.count == 1, let only = body.first else { return false }
        return only.isAlpha && only.isASCII
    }

    private static func isEnclosedNumber(_ c: Character) -> Bool {
        let v = c.code
        return (0x2460...0x249B).contains(v) || (0x24EA...0x24FF).contains(v) || (0x2776...0x2793).contains(v)
            || (0x3220...0x3229).contains(v) || (0x3280...0x3289).contains(v)
    }

    private static let leadingQuotes: Set<Character> = Set("\"'“‘«「『《〈【〔[{")

    /// Phần chữ CJK của một dòng thuộc lượt chuyên CJK. Chữ La-tinh kẹp giữa chữ CJK được giữ
    /// ("我用iPhone拍照"); chữ La-tinh ở đầu/cuối chỉ giữ khi chữ CJK chiếm ưu thế ("下载App"), còn
    /// lại là ô khác của bảng ("真的 Tran to") nên để lượt tự nhận diện lo. Số thứ tự đứng đầu
    /// ("1。好的") không thuộc về nội dung: để nguyên trên ảnh, không đưa đi dịch.
    static func cjkSegments(of line: OcrLine) -> [TextLine] {
        var out: [TextLine] = []
        for cell in cells(tokensOf(line), lineHeight: line.rect.height) {
            guard let firstCjk = cell.firstIndex(where: { hasCjkLetter($0.text) }),
                  let lastCjk = cell.lastIndex(where: { hasCjkLetter($0.text) }) else { continue }
            let all = cell.map { $0.text }.joined()
            let dominant = 2 * cjkCount(all) >= otherLetterCount(all)
            var lo = firstCjk
            var hi = lastCjk
            if dominant {
                lo = 0
                hi = cell.count - 1
            } else {
                // Dấu câu, chữ số dính sát chữ CJK ở hai đầu vẫn thuộc về nó ("好的。", "2024年")
                while lo > 0, !cell[lo - 1].text.contains(where: { $0.isAlpha }) { lo -= 1 }
                while hi + 1 < cell.count, !cell[hi + 1].text.contains(where: { $0.isAlpha }) { hi += 1 }
            }
            while lo < firstCjk, isListMarker(cell[lo].text) { lo += 1 }
            let part = Array(cell[lo...hi])
            out.append(TextLine(ParagraphBuilder.joinWords(part.map { $0.text }), union(part.map { $0.rect })))
        }
        return out
    }

    /// Phần của dòng thuộc lượt tự nhận diện còn dùng được: bỏ các từ đã có trong đoạn CJK (lượt
    /// này đọc chữ Hán thành rác) và các từ nằm trong vùng phiên âm.
    static func remainder(of line: OcrLine, covered: [CGRect], ruby: [CGRect]) -> [TextLine] {
        var out: [TextLine] = []
        for cell in cells(tokensOf(line), lineHeight: line.rect.height) {
            var run: [OcrToken] = []
            func flush() {
                if !run.isEmpty {
                    out.append(TextLine(ParagraphBuilder.joinWords(run.map { $0.text }), union(run.map { $0.rect })))
                    run = []
                }
            }
            for t in cell {
                let dropped = covered.contains { overlap(t.rect, $0) >= 0.3 }
                    || ruby.contains { coverage(of: t.rect, by: $0) >= 0.5 }
                if dropped {
                    flush()
                } else {
                    // Chữ CJK và chữ khác đứng cạnh nhau trong lượt này: tách thành hai mảnh
                    if let last = run.last, hasCjkLetter(last.text) != hasCjkLetter(t.text),
                       last.text.contains(where: { $0.isAlpha }), t.text.contains(where: { $0.isAlpha }) {
                        flush()
                    }
                    run.append(t)
                }
            }
            flush()
        }
        return out
    }

    /// Phần diện tích của `rect` nằm trong `other` (0...1).
    static func coverage(of rect: CGRect, by other: CGRect) -> CGFloat {
        let area = rect.width * rect.height
        if area <= 0 { return 0 }
        let inter = rect.intersection(other)
        if inter.isNull || inter.isEmpty { return 0 }
        return inter.width * inter.height / area
    }

    /// Diện tích giao chia cho diện tích của khung nhỏ hơn (0...1).
    static func overlap(_ a: CGRect, _ b: CGRect) -> CGFloat {
        let inter = a.intersection(b)
        if inter.isNull || inter.isEmpty { return 0 }
        let smaller = min(a.width * a.height, b.width * b.height)
        return smaller > 0 ? inter.width * inter.height / smaller : 0
    }

    private static func union(_ rects: [CGRect]) -> CGRect {
        var r = rects[0]
        for x in rects.dropFirst() { r = r.union(x) }
        return r
    }

    /// Nối các mảnh nằm cùng hàng và sát nhau (bộ nhận dạng có lúc cắt một dòng thành hai). Không
    /// nối chữ CJK với chữ khác, không nối qua khoảng trống lớn (ô khác của bảng), không nối hai
    /// mảnh nằm trên hai nền khác màu. Khoảng trống có hình chen giữa câu (emoji: "ПОСТАВЬТЕ ЛАЙК,
    /// ❤ если ВЫ считаете, что") thì vẫn nối khi mảnh sau viết tiếp câu của mảnh trước.
    /// - Parameter probe: tra màu nền, nét chữ trên ảnh (nil = chỉ xét hình học).
    static func joinRows(_ pieces: [TextLine], probe: StyleProbe? = nil) -> [TextLine] {
        let items = pieces.filter { !$0.text.isBlank && $0.width > 0 && $0.height > 0 }
        let sorted = items.enumerated().sorted { a, b in
            let ya = a.element.rect.midY
            let yb = b.element.rect.midY
            if ya != yb { return ya < yb }
            if a.element.left != b.element.left { return a.element.left < b.element.left }
            return a.offset < b.offset
        }.map { $0.element }
        var rows: [[TextLine]] = []
        for e in sorted {
            var found: Int?
            var k = rows.count - 1
            while k >= 0, k >= rows.count - 6 {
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
            let byX = row.enumerated().sorted { a, b in
                a.element.left != b.element.left ? a.element.left < b.element.left : a.offset < b.offset
            }.map { $0.element }
            var cur = byX[0]
            for next in byX.dropFirst() {
                let h = max(cur.height, next.height)
                let gap = next.left - cur.right
                let curCjk = hasCjkLetter(cur.text)
                let nextCjk = hasCjkLetter(next.text)
                let limit: CGFloat = curCjk && nextCjk ? 1.0 : 0.5
                let similar = min(cur.height, next.height) >= 0.6 * h
                // Hai mảnh trên hai nền khác màu là hai ô khác nhau
                let sameBackground = !(probe?.backgroundsDiffer(cur.rect, next.rect) ?? false)
                let compatible = curCjk == nextCjk && similar && sameBackground
                var join = compatible && gap <= limit * h && gap >= -0.5 * h
                if !join, compatible, !curCjk, gap > 0, gap <= 2 * h, let probe = probe,
                   LineStyleRules.continues(cur.text, next.text), probe.hasInk(between: cur.rect, and: next.rect) {
                    join = true
                }
                if join {
                    cur = TextLine(ParagraphBuilder.joinWords([cur.text, next.text]), cur.rect.union(next.rect))
                } else {
                    out.append(cur)
                    cur = next
                }
            }
            out.append(cur)
        }
        return out
    }

    private static func sameRow(_ row: [TextLine], _ e: TextLine) -> Bool {
        let hs = row.map { $0.height }.sorted()
        let h = hs[hs.count / 2]
        let centers = row.map { $0.rect.midY }.sorted()
        let cy = centers[centers.count / 2]
        if abs(e.rect.midY - cy) > 0.35 * max(h, e.height) { return false }
        let top = row.map { $0.top }.min() ?? e.top
        let bottom = row.map { $0.bottom }.max() ?? e.bottom
        return min(bottom, e.bottom) - max(top, e.top) >= 0.5 * min(h, e.height)
    }
}
