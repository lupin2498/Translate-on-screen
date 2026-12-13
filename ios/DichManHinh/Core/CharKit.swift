import Foundation

/// Phân loại ký tự theo Unicode, dùng chung cho các bước xử lý chữ OCR.
/// Xét theo scalar đầu tiên của ký tự (chữ có dấu tách rời vẫn tính theo chữ gốc).
extension Character {
    /// Mã Unicode của scalar đầu tiên.
    var code: UInt32 { unicodeScalars[unicodeScalars.startIndex].value }

    private var category: Unicode.GeneralCategory {
        unicodeScalars[unicodeScalars.startIndex].properties.generalCategory
    }

    /// Chữ cái (nhóm L*: La-tinh, Kirin, Hán, kana, hangul...), không gồm số và dấu câu.
    var isAlpha: Bool {
        switch category {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter: return true
        default: return false
        }
    }

    /// Chữ số thập phân (0-9 và chữ số của các hệ chữ khác); không gồm ½, ², chữ số Hán.
    var isDigit: Bool { category == .decimalNumber }

    var isAlnum: Bool { isAlpha || isDigit }

    var isUpper: Bool { category == .uppercaseLetter }

    var isLower: Bool { category == .lowercaseLetter }

    /// Chữ Hán (CJK Unified Ideographs và phần mở rộng A).
    var isHan: Bool {
        let c = code
        return (0x4E00...0x9FFF).contains(c) || (0x3400...0x4DBF).contains(c)
    }

    /// Hiragana/katakana.
    var isKana: Bool { (0x3040...0x30FF).contains(code) }

    var isHangul: Bool {
        let c = code
        return (0xAC00...0xD7AF).contains(c) || (0x1100...0x11FF).contains(c) || (0x3130...0x318F).contains(c)
    }

    /// Chữ Kirin (gồm cả phần bổ sung).
    var isCyrillic: Bool { (0x0400...0x052F).contains(code) }

    /// Ký tự thuộc vùng CJK: kana, chữ Hán, hangul, dấu câu CJK và ký tự toàn độ rộng.
    var isCjk: Bool {
        let c = code
        return (0x3040...0x30FF).contains(c) || (0x3400...0x4DBF).contains(c) || (0x4E00...0x9FFF).contains(c)
            || (0xFF00...0xFFEF).contains(c) || (0x3000...0x303F).contains(c) || (0xAC00...0xD7AF).contains(c)
    }

    /// Chữ cái thuộc hệ chữ La-tinh (kể cả chữ có dấu của tiếng Việt, Pháp, Đức...).
    var isLatinLetter: Bool {
        guard isAlpha else { return false }
        let c = code
        switch c {
        case 0x0041...0x005A, 0x0061...0x007A: return true
        case 0x00AA, 0x00BA, 0x00C0...0x00D6, 0x00D8...0x00F6, 0x00F8...0x02B8: return true
        case 0x02E0...0x02E4: return true
        case 0x1D00...0x1D25, 0x1D2C...0x1D5C, 0x1D62...0x1D65, 0x1D6B...0x1D77, 0x1D79...0x1DBE: return true
        case 0x1E00...0x1EFF: return true
        case 0x2071, 0x207F, 0x2090...0x209C, 0x212A, 0x212B, 0x2132, 0x214E, 0x2184: return true
        case 0x2C60...0x2C7F, 0xA722...0xA787, 0xA78B...0xA7FF, 0xAB30...0xAB5A, 0xAB5C...0xAB64: return true
        case 0xFB00...0xFB06, 0xFF21...0xFF3A, 0xFF41...0xFF5A: return true
        default: return false
        }
    }
}

extension String {
    /// Rỗng hoặc chỉ có khoảng trắng.
    var isBlank: Bool { allSatisfy { $0.isWhitespace } }

    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Bỏ các ký tự thuộc `set` ở đầu chuỗi.
    func trimmingStart(_ set: Set<Character>) -> Substring {
        var s = self[...]
        while let f = s.first, set.contains(f) { s = s.dropFirst() }
        return s
    }

    /// Bỏ các ký tự thuộc `set` ở cuối chuỗi.
    func trimmingEnd(_ set: Set<Character>) -> Substring {
        var s = self[...]
        while let l = s.last, set.contains(l) { s = s.dropLast() }
        return s
    }
}
