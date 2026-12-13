import Foundation

/// Điểm ảnh RGBA 8 bit của một ảnh (hàng đầu tiên là hàng trên cùng), dùng để lấy màu nền vùng chữ
/// và phân tích bố cục dòng chữ.
struct PixelBuffer {
    let width: Int
    let height: Int
    let bytesPerRow: Int
    private(set) var data: [UInt8]

    init(width: Int, height: Int, bytesPerRow: Int, data: [UInt8]) {
        self.width = width
        self.height = height
        self.bytesPerRow = bytesPerRow
        self.data = data
    }

    /// Tô kín `rect` (toạ độ pixel, cắt theo mép ảnh) bằng một màu.
    mutating func fill(_ rect: CGRect, with color: RGB) {
        let x0 = max(0, Int(rect.minX.rounded(.down)))
        let y0 = max(0, Int(rect.minY.rounded(.down)))
        let x1 = min(width, Int(rect.maxX.rounded(.up)))
        let y1 = min(height, Int(rect.maxY.rounded(.up)))
        if x1 <= x0 || y1 <= y0 { return }
        let r = UInt8(clamping: color.r)
        let g = UInt8(clamping: color.g)
        let b = UInt8(clamping: color.b)
        for y in y0..<y1 {
            var o = y * bytesPerRow + x0 * 4
            for _ in x0..<x1 {
                if o + 2 < data.count {
                    data[o] = r
                    data[o + 1] = g
                    data[o + 2] = b
                }
                o += 4
            }
        }
    }

    /// Màu chiếm nhiều nhất trong `rect` (toạ độ pixel): coi là màu nền của vùng chữ.
    /// Nét chữ chỉ chiếm phần nhỏ diện tích nên màu nền thắng; lấy trung bình trong nhóm màu thắng.
    func dominantColor(in rect: CGRect) -> RGB? {
        let x0 = max(0, Int(rect.minX.rounded(.down)))
        let y0 = max(0, Int(rect.minY.rounded(.down)))
        let x1 = min(width, Int(rect.maxX.rounded(.up)))
        let y1 = min(height, Int(rect.maxY.rounded(.up)))
        if x1 <= x0 || y1 <= y0 { return nil }
        // Lấy mẫu thưa: tối đa khoảng 48 x 32 điểm
        let stepX = max(1, (x1 - x0) / 48)
        let stepY = max(1, (y1 - y0) / 32)
        var counts = [Int: (n: Int, r: Int, g: Int, b: Int)]()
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
                    let r = Int(data[o])
                    let g = Int(data[o + 1])
                    let b = Int(data[o + 2])
                    let key = (r >> 4) << 8 | (g >> 4) << 4 | (b >> 4)
                    var e = counts[key] ?? (0, 0, 0, 0)
                    e.n += 1
                    e.r += r
                    e.g += g
                    e.b += b
                    counts[key] = e
                }
                x += stepX
            }
            y += stepY
        }
        // Nhóm thắng: đông nhất; hoà thì lấy khoá nhỏ hơn để kết quả ổn định
        var best: (key: Int, value: (n: Int, r: Int, g: Int, b: Int))?
        for (key, value) in counts {
            if let b = best {
                if value.n > b.value.n || (value.n == b.value.n && key < b.key) { best = (key, value) }
            } else {
                best = (key, value)
            }
        }
        guard let win = best?.value, win.n > 0 else { return nil }
        return RGB(win.r / win.n, win.g / win.n, win.b / win.n)
    }
}

extension RGB {
    /// Trộn màu này (độ đậm `alpha`) lên trên màu `under`.
    func blended(over under: RGB, alpha: Double) -> RGB {
        let a = min(1, max(0, alpha))
        func mix(_ top: Int, _ bottom: Int) -> Int { Int((Double(top) * a + Double(bottom) * (1 - a)).rounded()) }
        return RGB(mix(r, under.r), mix(g, under.g), mix(b, under.b))
    }
}
