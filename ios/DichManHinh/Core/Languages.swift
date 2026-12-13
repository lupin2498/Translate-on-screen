import Foundation

struct Language: Equatable, Identifiable {
    let code: String
    let name: String

    var id: String { code }
}

/// Danh sách ngôn ngữ được Google Dịch hỗ trợ (cùng danh sách với bản Android).
enum Languages {
    static let auto = "auto"

    private static let raw: [(code: String, english: String)] = [
        ("af", "Afrikaans"), ("sq", "Albanian"), ("am", "Amharic"), ("ar", "Arabic"), ("hy", "Armenian"),
        ("as", "Assamese"), ("ay", "Aymara"), ("az", "Azerbaijani"), ("bm", "Bambara"), ("eu", "Basque"),
        ("be", "Belarusian"), ("bn", "Bengali"), ("bho", "Bhojpuri"), ("bs", "Bosnian"), ("bg", "Bulgarian"),
        ("ca", "Catalan"), ("ceb", "Cebuano"), ("ny", "Chichewa"), ("zh-CN", "Chinese (Simplified)"),
        ("zh-TW", "Chinese (Traditional)"), ("co", "Corsican"), ("hr", "Croatian"), ("cs", "Czech"),
        ("da", "Danish"), ("dv", "Dhivehi"), ("doi", "Dogri"), ("nl", "Dutch"), ("en", "English"),
        ("eo", "Esperanto"), ("et", "Estonian"), ("ee", "Ewe"), ("tl", "Filipino"), ("fi", "Finnish"),
        ("fr", "French"), ("fy", "Frisian"), ("gl", "Galician"), ("ka", "Georgian"), ("de", "German"),
        ("el", "Greek"), ("gn", "Guarani"), ("gu", "Gujarati"), ("ht", "Haitian Creole"), ("ha", "Hausa"),
        ("haw", "Hawaiian"), ("iw", "Hebrew"), ("hi", "Hindi"), ("hmn", "Hmong"), ("hu", "Hungarian"),
        ("is", "Icelandic"), ("ig", "Igbo"), ("ilo", "Ilocano"), ("id", "Indonesian"), ("ga", "Irish"),
        ("it", "Italian"), ("ja", "Japanese"), ("jw", "Javanese"), ("kn", "Kannada"), ("kk", "Kazakh"),
        ("km", "Khmer"), ("rw", "Kinyarwanda"), ("gom", "Konkani"), ("ko", "Korean"), ("kri", "Krio"),
        ("ku", "Kurdish (Kurmanji)"), ("ckb", "Kurdish (Sorani)"), ("ky", "Kyrgyz"), ("lo", "Lao"),
        ("la", "Latin"), ("lv", "Latvian"), ("ln", "Lingala"), ("lt", "Lithuanian"), ("lg", "Luganda"),
        ("lb", "Luxembourgish"), ("mk", "Macedonian"), ("mai", "Maithili"), ("mg", "Malagasy"), ("ms", "Malay"),
        ("ml", "Malayalam"), ("mt", "Maltese"), ("mi", "Maori"), ("mr", "Marathi"), ("mni-Mtei", "Meiteilon (Manipuri)"),
        ("lus", "Mizo"), ("mn", "Mongolian"), ("my", "Myanmar (Burmese)"), ("ne", "Nepali"), ("no", "Norwegian"),
        ("or", "Odia (Oriya)"), ("om", "Oromo"), ("ps", "Pashto"), ("fa", "Persian"), ("pl", "Polish"),
        ("pt", "Portuguese"), ("pa", "Punjabi"), ("qu", "Quechua"), ("ro", "Romanian"), ("ru", "Russian"),
        ("sm", "Samoan"), ("sa", "Sanskrit"), ("gd", "Scots Gaelic"), ("nso", "Sepedi"), ("sr", "Serbian"),
        ("st", "Sesotho"), ("sn", "Shona"), ("sd", "Sindhi"), ("si", "Sinhala"), ("sk", "Slovak"),
        ("sl", "Slovenian"), ("so", "Somali"), ("es", "Spanish"), ("su", "Sundanese"), ("sw", "Swahili"),
        ("sv", "Swedish"), ("tg", "Tajik"), ("ta", "Tamil"), ("tt", "Tatar"), ("te", "Telugu"), ("th", "Thai"),
        ("ti", "Tigrinya"), ("ts", "Tsonga"), ("tr", "Turkish"), ("tk", "Turkmen"), ("ak", "Twi"),
        ("uk", "Ukrainian"), ("ur", "Urdu"), ("ug", "Uyghur"), ("uz", "Uzbek"), ("vi", "Vietnamese"),
        ("cy", "Welsh"), ("xh", "Xhosa"), ("yi", "Yiddish"), ("yo", "Yoruba"), ("zu", "Zulu"),
    ]

    /// Mã ngôn ngữ Google Dịch hỗ trợ.
    static let codes: Set<String> = Set(raw.map { $0.code })

    private static let vi = Locale(identifier: "vi")

    private static func displayName(_ code: String, _ english: String) -> String {
        let tag: String
        switch code {
        case "iw": tag = "he"
        case "jw": tag = "jv"
        case "zh-CN": return "Tiếng Trung (Giản thể)"
        case "zh-TW": return "Tiếng Trung (Phồn thể)"
        default: tag = code.split(separator: "-").first.map(String.init) ?? code
        }
        let localName = vi.localizedString(forLanguageCode: tag) ?? ""
        let name: String
        if localName.isBlank || localName.caseInsensitiveCompare(tag) == .orderedSame {
            name = english
        } else {
            name = localName.prefix(1).uppercased(with: vi) + localName.dropFirst()
        }
        return name == english ? name : "\(name) (\(english))"
    }

    /// Ngôn ngữ đích (không có tự nhận diện), xếp theo tên tiếng Việt.
    static let targets: [Language] = raw.map { Language(code: $0.code, name: displayName($0.code, $0.english)) }
        .sorted { $0.name.compare($1.name, options: [.caseInsensitive], range: nil, locale: vi) == .orderedAscending }

    /// Ngôn ngữ nguồn (có "tự nhận diện" ở đầu).
    static func sources(autoLabel: String) -> [Language] {
        [Language(code: auto, name: autoLabel)] + targets
    }

    /// Tên hiển thị của một mã ngôn ngữ (trả về chính mã nếu không có trong danh sách).
    static func name(of code: String) -> String {
        targets.first { $0.code == code }?.name ?? code
    }
}
