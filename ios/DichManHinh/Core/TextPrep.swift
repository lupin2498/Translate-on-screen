import Foundation

/// Chuẩn bị chữ OCR trước khi gửi đi dịch. Chữ đọc từ video thường lẫn "rác" làm hỏng câu:
/// - khoảng trắng giữa chữ Hán ("不 是" bị dịch thành "không, nó đấy" thay vì "không phải");
/// - ký tự lạ do đọc nhầm hình ảnh/viền chữ: "ОНА\`", "ПРЯМО).ПЕРЕД", "Жанна © Болотова", "и//)1";
/// - chữ IN HOA toàn bộ (tiêu đề video) khiến máy dịch kém hơn chữ thường (coi như viết tắt, tên riêng).
enum TextPrep {
    private static let loneSymbol = try! NSRegularExpression(pattern: #"(?<=\p{L})\s+[©®™]+\s+(?=\p{L})"#)
    private static let junkTail = try! NSRegularExpression(
        pattern: #"(?<=\p{L})[/|\\`)\]}]*[/|\\`][/|\\`)\]}]*\d*(?=\s|$)"#)
    private static let spaces = try! NSRegularExpression(pattern: #"[ \t]{2,}"#)

    private static func replace(_ regex: NSRegularExpression, in s: String, with template: String) -> String {
        regex.stringByReplacingMatches(in: s, range: NSRange(location: 0, length: s.utf16.count),
                                       withTemplate: template)
    }

    /// Làm sạch chữ OCR (giữ nguyên nghĩa, chỉ bỏ ký tự rác và khoảng trắng thừa).
    static func clean(_ text: String) -> String {
        var s = joinCjkSpaces(fixMixedScript(text))
        s = replace(loneSymbol, in: s, with: " ")
        s = replace(junkTail, in: s, with: "")
        s = dropUnbalancedClosers(s)
        return replace(spaces, in: s, with: " ").trimmed
    }

    /// Cặp chữ La-tinh / Kirin trông giống hệt nhau mà OCR hay đọc lẫn (La-tinh -> Kirin).
    private static let latToCyr: [Character: Character] = [
        "a": "\u{0430}", "c": "\u{0441}", "e": "\u{0435}", "o": "\u{043E}", "p": "\u{0440}",
        "x": "\u{0445}", "y": "\u{0443}", "k": "\u{043A}",
        "A": "\u{0410}", "B": "\u{0412}", "C": "\u{0421}", "E": "\u{0415}", "H": "\u{041D}",
        "K": "\u{041A}", "M": "\u{041C}", "O": "\u{041E}", "P": "\u{0420}", "T": "\u{0422}",
        "X": "\u{0425}", "Y": "\u{0423}",
    ]
    private static let cyrToLat: [Character: Character] = {
        var map: [Character: Character] = [:]
        for (lat, cyr) in latToCyr { map[cyr] = lat }
        return map
    }()

    private static func isCyrillicBasic(_ c: Character) -> Bool { (0x0400...0x04FF).contains(c.code) }

    private static func isAsciiLatin(_ c: Character) -> Bool {
        let v = c.code
        return c.unicodeScalars.count == 1 && ((0x41...0x5A).contains(v) || (0x61...0x7A).contains(v))
    }

    /// Một từ lẫn cả chữ La-tinh và chữ Kirin là do OCR đọc lẫn chữ trông giống nhau ("Пpивeт" có p, e
    /// La-tinh): đổi các chữ lẫn về bộ chữ chiếm đa số trong từ, để máy dịch nhận ra đúng từ "Привет".
    /// Chỉ đổi khi mọi chữ thiểu số đều có chữ giống hệt ở bộ chữ kia; từ thuần một bộ chữ giữ nguyên.
    static func fixMixedScript(_ s: String) -> String {
        if !s.contains(where: isCyrillicBasic) || !s.contains(where: isAsciiLatin) { return s }
        var sb = Array(s)
        var i = 0
        while i < sb.count {
            if !sb[i].isAlpha {
                i += 1
                continue
            }
            var j = i
            var cyr = 0
            var lat = 0
            while j < sb.count && sb[j].isAlpha {
                if isCyrillicBasic(sb[j]) { cyr += 1 } else if isAsciiLatin(sb[j]) { lat += 1 }
                j += 1
            }
            if cyr > 0 && lat > 0 {
                let word = sb[i..<j]
                let toCyr = cyr >= lat && word.allSatisfy { !isAsciiLatin($0) || latToCyr[$0] != nil }
                let toLat = !toCyr && lat > cyr && word.allSatisfy { !isCyrillicBasic($0) || cyrToLat[$0] != nil }
                if toCyr || toLat {
                    for k in i..<j {
                        let c = sb[k]
                        sb[k] = (toCyr ? latToCyr[c] : cyrToLat[c]) ?? c
                    }
                }
            }
            i = j
        }
        return String(sb)
    }

    /// Tiếng Trung/Nhật không dùng khoảng trắng giữa các chữ: khoảng trắng ở đó là do OCR.
    static func joinCjkSpaces(_ text: String) -> String {
        let s = Array(text)
        var sb: [Character] = []
        sb.reserveCapacity(s.count)
        var i = 0
        while i < s.count {
            let c = s[i]
            if c == " ", let last = sb.last, noSpaceScript(last) {
                var j = i
                while j < s.count && s[j] == " " { j += 1 }
                if j < s.count && noSpaceScript(s[j]) {
                    i = j
                    continue
                }
            }
            sb.append(c)
            i += 1
        }
        return String(sb)
    }

    /// Chữ Hán, kana, dấu câu CJK, ký tự toàn độ rộng (không gồm Hangul: tiếng Hàn có dấu cách).
    private static func noSpaceScript(_ ch: Character) -> Bool {
        let c = ch.code
        return (0x3000...0x30FF).contains(c) || (0x3400...0x4DBF).contains(c) || (0x4E00...0x9FFF).contains(c)
            || (0xF900...0xFAFF).contains(c) || (0xFF00...0xFF9F).contains(c)
    }

    /// Bỏ dấu đóng ngoặc không có dấu mở tương ứng đứng ngay sau một từ: "ПРЯМО).ПЕРЕД" -> "ПРЯМО ПЕРЕД".
    /// Giữ đánh số kiểu "1)", "a)" và mặt cười ":)".
    static func dropUnbalancedClosers(_ text: String) -> String {
        let s = Array(text)
        var sb: [Character] = []
        sb.reserveCapacity(s.count)
        var depth = 0
        var i = 0
        while i < s.count {
            let c = s[i]
            let isCloser = c == ")" || c == "]" || c == "}"
            if c == "(" || c == "[" || c == "{" {
                depth += 1
                sb.append(c)
            } else if isCloser && depth > 0 {
                depth -= 1
                sb.append(c)
            } else if isCloser && lettersBefore(sb) >= 2 {
                let next: Character? = i + 1 < s.count ? s[i + 1] : nil
                let afterNext: Character? = i + 2 < s.count ? s[i + 2] : nil
                if let n = next, ".,;:".contains(n), let a = afterNext, a.isAlpha {
                    sb.append(" ") // ")." dính liền chữ sau: rác, không phải hết câu
                    i += 2
                    continue
                }
                if let n = next, n.isAlpha { sb.append(" ") }
            } else {
                sb.append(c)
            }
            i += 1
        }
        return String(sb)
    }

    private static func lettersBefore(_ sb: [Character]) -> Int {
        var n = 0
        var k = sb.count - 1
        while k >= 0 && sb[k].isAlpha {
            n += 1
            k -= 1
        }
        return n
    }

    /// Đoạn viết IN HOA toàn bộ (ít nhất 2 từ): "ОНА ПОЗВОНИЛА СОПЕРНИЦЕ", "BREAKING NEWS TODAY".
    static func isAllCaps(_ text: String) -> Bool {
        var upper = 0
        var lower = 0
        for c in text {
            if c.isUpper { upper += 1 } else if c.isLower { lower += 1 }
        }
        if upper + lower < 6 || Double(upper) < 0.9 * Double(upper + lower) { return false }
        let words = text.split(whereSeparator: { $0.isWhitespace })
        return words.filter { w in w.filter { $0.isAlpha }.count >= 2 }.count >= 2
    }

    /// "ОНА ПОЗВОНИЛА. ПЕРЕД СВАДЬБОЙ" -> "Она позвонила. Перед свадьбой".
    static func toSentenceCase(_ text: String) -> String {
        let lower = Array(text.lowercased())
        var sb = ""
        var capNext = true
        for (i, c) in lower.enumerated() {
            if capNext && c.isAlpha {
                let up = c.uppercased()
                sb += up.count == 1 ? up : String(c)
                capNext = false
                continue
            }
            sb.append(c)
            let nextIsSpaceOrEnd = i + 1 < lower.count ? lower[i + 1].isWhitespace : true
            if (".!?…".contains(c) && nextIsSpaceOrEnd) || c == "\n" { capNext = true }
        }
        return sb
    }
}
