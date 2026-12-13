import Foundation

/// Màu RGB (mỗi kênh 0...255), lưu được vào UserDefaults.
struct RGB: Equatable, Hashable, Codable {
    var r: Int
    var g: Int
    var b: Int

    init(_ r: Int, _ g: Int, _ b: Int) {
        self.r = min(255, max(0, r))
        self.g = min(255, max(0, g))
        self.b = min(255, max(0, b))
    }

    static let white = RGB(255, 255, 255)
    static let black = RGB(0, 0, 0)
    /// Màu chữ mặc định (gần đen).
    static let ink = RGB(20, 20, 20)

    /// Độ sáng cảm nhận 0...1.
    var luminance: Double {
        (0.299 * Double(r) + 0.587 * Double(g) + 0.114 * Double(b)) / 255
    }

    var hex: String { String(format: "#%02X%02X%02X", r, g, b) }
}

/// Kiểu hiển thị của chữ sau khi dịch (người dùng chỉnh trong màn hình Cài đặt).
struct OverlayStyle: Equatable, Codable {
    enum FontKind: String, Codable, CaseIterable, Identifiable {
        case system
        case serif
        case mono
        case rounded

        var id: String { rawValue }

        var label: String {
            switch self {
            case .system: return "Hệ thống"
            case .serif: return "Có chân (Serif)"
            case .mono: return "Đơn cách (Monospace)"
            case .rounded: return "Bo tròn (Rounded)"
            }
        }
    }

    /// Không tô nền, chỉ vẽ chữ (có viền chữ để dễ đọc).
    var transparentBg = false
    /// Nền lấy theo màu vùng chữ gốc trên ảnh (để bản dịch hoà vào ảnh).
    var autoBg = true
    /// Màu nền khi không lấy theo ảnh.
    var bgColor = RGB.white
    /// Độ đậm của nền 0...100 (%).
    var bgOpacity = 100
    /// Màu chữ tự chọn (đen/trắng) theo độ sáng của nền.
    var autoTextColor = true
    /// Màu chữ khi không tự chọn.
    var textColor = RGB.ink
    /// Tự chỉnh cỡ chữ cho vừa khung chữ gốc.
    var autoSize = true
    /// Cỡ chữ cố định (pt) khi `autoSize` tắt.
    var textSize = 16
    var font = FontKind.system
    var bold = false
    /// Viền quanh nét chữ.
    var outline = false
    /// Khung viền quanh từng khối bản dịch.
    var border = false

    static let minSize = 8
    static let maxSize = 40
    static let `default` = OverlayStyle()

    /// Bảng màu cho nền và chữ (giống bản Android).
    static let colors: [RGB] = [
        .white, .black, RGB(32, 33, 36), RGB(255, 241, 118),
        RGB(255, 235, 59), RGB(255, 152, 0), RGB(244, 67, 54),
        RGB(233, 30, 99), RGB(156, 39, 176), RGB(26, 115, 232),
        RGB(3, 169, 244), RGB(0, 150, 136), RGB(76, 175, 80),
        RGB(121, 85, 72), RGB(158, 158, 158), .ink,
    ]

    init() {}

    private enum CodingKeys: String, CodingKey {
        case transparentBg, autoBg, bgColor, bgOpacity, autoTextColor, textColor
        case autoSize, textSize, font, bold, outline, border
    }

    /// Đọc khoan dung: khoá thiếu hoặc giá trị lạ thì dùng mặc định (dữ liệu của phiên bản khác).
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = OverlayStyle()
        transparentBg = (try? c.decode(Bool.self, forKey: .transparentBg)) ?? d.transparentBg
        autoBg = (try? c.decode(Bool.self, forKey: .autoBg)) ?? d.autoBg
        bgColor = (try? c.decode(RGB.self, forKey: .bgColor)) ?? d.bgColor
        bgOpacity = min(100, max(0, (try? c.decode(Int.self, forKey: .bgOpacity)) ?? d.bgOpacity))
        autoTextColor = (try? c.decode(Bool.self, forKey: .autoTextColor)) ?? d.autoTextColor
        textColor = (try? c.decode(RGB.self, forKey: .textColor)) ?? d.textColor
        autoSize = (try? c.decode(Bool.self, forKey: .autoSize)) ?? d.autoSize
        textSize = min(Self.maxSize, max(Self.minSize, (try? c.decode(Int.self, forKey: .textSize)) ?? d.textSize))
        font = (try? c.decode(FontKind.self, forKey: .font)) ?? d.font
        bold = (try? c.decode(Bool.self, forKey: .bold)) ?? d.bold
        outline = (try? c.decode(Bool.self, forKey: .outline)) ?? d.outline
        border = (try? c.decode(Bool.self, forKey: .border)) ?? d.border
    }

    /// Độ đậm của nền 0...1 (0 khi nền trong suốt).
    var backgroundAlpha: Double {
        transparentBg ? 0 : Double(min(100, max(0, bgOpacity))) / 100
    }

    /// Màu nền của một khối; `sampled` là màu nền của vùng chữ gốc trên ảnh (nếu lấy được).
    func background(sampled: RGB?) -> RGB {
        if autoBg, let s = sampled { return s }
        return bgColor
    }

    /// Màu chữ của một khối trên nền `background` (nền thực tế nhìn thấy dưới chữ).
    func foreground(on background: RGB) -> RGB {
        if !autoTextColor { return textColor }
        return background.luminance > 0.55 ? .ink : .white
    }

    /// Màu viền chữ tương phản với màu chữ.
    static func outlineColor(for text: RGB) -> RGB {
        text.luminance > 0.5 ? .black : .white
    }

    /// Không có nền (hoặc nền quá nhạt) thì luôn vẽ viền chữ, nếu không chữ dịch lẫn vào chữ gốc.
    var drawsOutline: Bool {
        outline || transparentBg || backgroundAlpha < 0.24
    }

    // MARK: - Lưu / đọc

    static let storageKey = "overlay_style"

    static func load(from defaults: UserDefaults = .standard) -> OverlayStyle {
        guard let data = defaults.data(forKey: storageKey),
              let style = try? JSONDecoder().decode(OverlayStyle.self, from: data)
        else { return OverlayStyle() }
        return style
    }

    func save(to defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) {
            defaults.set(data, forKey: Self.storageKey)
        }
    }
}
