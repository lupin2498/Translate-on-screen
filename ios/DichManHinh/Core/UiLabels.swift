import Foundation

/// Nhãn giao diện là tên riêng / tên tính năng ("Shorts", "Reels"...) không nên dịch.
///
/// Google dịch một từ đứng riêng theo nghĩa đen: nút "Shorts" của YouTube thành "quần short",
/// "Reels" thành "cuộn phim". Hai dấu hiệu nhận ra loại nhãn này:
/// 1. Tên tính năng/ứng dụng quen thuộc đứng một mình cả khối (`isKnownName`).
/// 2. Một từ viết hoa đứng riêng trong một hàng nhãn mà các nhãn khác đã ở ngôn ngữ đích (thanh điều
///    hướng của ứng dụng đã Việt hoá: "Trang chủ | Shorts | Kênh đăng ký | Bạn"): ứng dụng đã dịch
///    mọi nhãn, nhãn còn để nguyên là tên riêng.
enum UiLabels {
    /// Một khối chữ trên màn hình. `isTarget` = đã ở ngôn ngữ đích.
    struct Item {
        var text: String
        var rect: CGRect
        var lines: Int
        var isTarget: Bool

        var height: CGFloat { rect.height }
        var centerY: CGFloat { rect.midY }
    }

    /// Tên tính năng/ứng dụng mà nghĩa đen sai hẳn (viết thường để so sánh). Chỉ gồm tên không thể
    /// nhầm với từ thường: "Keep", "Files", "Drive"... vẫn cần dịch khi ứng dụng là tiếng nước ngoài.
    private static let names: Set<String> = [
        "shorts", "reels", "messenger", "youtube", "facebook", "instagram", "tiktok", "zalo",
        "telegram", "whatsapp", "gmail", "google",
    ]

    private static let singleName = try! NSRegularExpression(pattern: "^[A-Z][A-Za-z0-9+.'’-]{2,13}$")

    /// Khối chỉ gồm đúng một tên tính năng/ứng dụng quen thuộc, viết hoa chữ đầu ("Shorts", "REELS").
    static func isKnownName(_ text: String) -> Bool {
        let t = text.trimmed
        guard let first = t.first else { return false }
        return first.isUpper && names.contains(t.lowercased())
    }

    /// Một từ La-tinh viết hoa chữ đầu, 3–14 ký tự: dạng của tên riêng trên nhãn.
    private static func looksLikeName(_ text: String) -> Bool {
        let t = text.trimmed
        let range = NSRange(t.startIndex..<t.endIndex, in: t)
        return singleName.firstMatch(in: t, options: [], range: range) != nil
    }

    private static func words(_ text: String) -> Int {
        text.split(whereSeparator: { $0.isWhitespace }).count
    }

    private static func sameRow(_ a: Item, _ b: Item) -> Bool {
        let big = max(a.height, b.height)
        let small = min(a.height, b.height)
        if small <= 0 || big > 1.7 * small { return false }
        return abs(a.centerY - b.centerY) <= 0.5 * big
    }

    private static func isNumber(_ text: String) -> Bool { !text.contains { $0.isAlpha } }

    /// Chỉ số các khối là nhãn tên riêng nên giữ nguyên, không gửi đi dịch.
    static func keep(_ items: [Item]) -> Set<Int> {
        var out = Set<Int>()
        for (i, it) in items.enumerated() {
            if it.isTarget || it.lines != 1 { continue }
            if isKnownName(it.text) {
                out.insert(i)
                continue
            }
            if !looksLikeName(it.text) { continue }
            let row = items.indices.filter { j in j != i && items[j].lines == 1 && sameRow(it, items[j]) }
            // Hàng nhãn ngắn, đã Việt hoá: ≥ 2 nhãn ở ngôn ngữ đích, không có câu chữ nước ngoài nào khác
            let target = row.filter { j in items[j].isTarget && words(items[j].text) <= 3 }.count
            let foreign = row.filter { j in
                !items[j].isTarget && !looksLikeName(items[j].text) && !isNumber(items[j].text)
            }.count
            if target >= 2 && foreign == 0 { out.insert(i) }
        }
        return out
    }
}
