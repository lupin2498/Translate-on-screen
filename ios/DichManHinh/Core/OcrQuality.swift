import Foundation

/// Đánh giá chất lượng chữ OCR.
///
/// Bộ nhận dạng chữ La-tinh đọc chữ Kirin (tiếng Nga, Ukraina...) thành chữ La-tinh trông giống:
/// "Николай Губенко готовился" -> "HKONan y6eHKO roTOBAncA". Kiểu chữ rác này có dấu hiệu rõ:
/// - chữ số kẹp giữa chữ cái (б -> 6, з -> 3, д -> 9): "y6eHKO", "no3BOHMna", "5onoroBa";
/// - chữ hoa/thường đảo liên tục trong một từ: "roTOBAncA", "MapuaHHe", "CeMbneT", "cnMUKOM".
enum OcrQuality {
    private static let tokenSeparators: Set<Character> = Set(",.;:!?«»\"“”()[]{}…—–")

    /// Một từ có dấu hiệu là chữ Kirin bị đọc thành La-tinh.
    static func isMisreadToken(_ token: String) -> Bool {
        var t = Array(token)
        while let f = t.first, !f.isAlnum { t.removeFirst() }
        while let l = t.last, !l.isAlnum { t.removeLast() }
        if t.count < 3 || t.filter({ $0.isAlpha }).count < 2 { return false }
        if t.count >= 3 {
            for i in 1..<(t.count - 1) {
                let a = t[i - 1]
                let b = t[i + 1]
                if !t[i].isDigit || !a.isAlpha || !b.isAlpha { continue }
                if b == "s" && i + 1 == t.count - 1 { continue } // số nhiều: MP3s, A4s
                if a.isLower || b.isLower || t.count >= 5 { return true } // H2O, B2B thì không
            }
        }
        if t[0].isDigit && t[1].isAlpha && t[1].isLower && t.dropFirst().allSatisfy({ $0.isAlpha }) { return true }

        // Các "đoạn" liên tiếp cùng kiểu hoa/thường của phần chữ cái: (là chữ hoa, độ dài)
        var runs: [(upper: Bool, length: Int)] = []
        for c in t where c.isAlpha {
            let up = c.isUpper
            if let last = runs.last, last.upper == up {
                runs[runs.count - 1].length += 1
            } else {
                runs.append((up, 1))
            }
        }
        let n = runs.count
        if n >= 5 { return true } // đảo hoa/thường liên tục: CeMbneT, cyMraeTe
        if n >= 2 && runs[0].upper && runs[0].length >= 2 && runs[1].length >= 2 { return true } // HKONan
        if n >= 3 && runs[0].upper && runs[0].length >= 2 { return true } // MMHVCTpOM, COnEPHNUE
        if n >= 3 {
            for i in 1..<(n - 1) where runs[i].upper && runs[i].length >= 2 && !runs[i + 1].upper {
                return true // roTOBAncA
            }
        }
        // chữ thường rồi kết thúc bằng 3+ chữ hoa: nocneAHMM, cnMUKOM (macOS, iOS thì không)
        if n >= 2 && !runs[n - 2].upper && runs[n - 2].length >= 2 && runs[n - 1].upper && runs[n - 1].length >= 3 {
            return true
        }
        return false
    }

    private static func tokens(_ text: String) -> [String] {
        text.split(whereSeparator: { $0.isWhitespace || tokenSeparators.contains($0) })
            .filter { tok in tok.filter { $0.isAlpha }.count >= 2 }
            .map(String.init)
    }

    /// Số từ đáng ngờ trong dòng.
    static func misreadTokenCount(_ text: String) -> Int {
        tokens(text).filter { isMisreadToken($0) }.count
    }

    /// Dòng có vẻ là chữ Kirin bị đọc thành La-tinh (đủ nhiều từ đáng ngờ).
    static func isMisreadLine(_ text: String) -> Bool {
        let toks = tokens(text)
        if toks.isEmpty { return false }
        let bad = toks.filter { isMisreadToken($0) }.count
        let ratio = Double(bad) / Double(toks.count)
        return toks.count <= 4 ? (bad >= 1 && ratio >= 0.3) : (bad >= 2 && ratio >= 0.25)
    }

    /// Tỉ lệ chữ cái Kirin trong số chữ cái.
    static func cyrillicRatio(_ text: String) -> Double {
        var letters = 0
        var cyr = 0
        for c in text where c.isAlpha {
            letters += 1
            if c.isCyrillic { cyr += 1 }
        }
        return letters == 0 ? 0 : Double(cyr) / Double(letters)
    }

    /// Tỉ lệ chữ cái không phải La-tinh (cho các bộ chữ khác: Ả Rập, Thái, Hy Lạp...).
    static func nonLatinRatio(_ text: String) -> Double {
        var letters = 0
        var other = 0
        for c in text where c.isAlpha {
            letters += 1
            if !c.isLatinLetter { other += 1 }
        }
        return letters == 0 ? 0 : Double(other) / Double(letters)
    }
}
