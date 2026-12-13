import Foundation

/// Kết quả ghép các lượt nhận dạng thành khối chữ.
struct OcrAssembly {
    /// Các dòng sau khi hợp nhất các lượt (ghi log, kiểm thử).
    var lines: [TextLine]
    /// Các khối chữ đáng dịch (đoạn văn, ô bảng).
    var blocks: [OcrBlock]
}

/// Từ kết quả thô của các lượt nhận dạng tới các khối chữ: hợp nhất các lượt -> ghép dòng thành
/// đoạn -> bỏ khối không có gì để dịch. Không phụ thuộc bộ nhận dạng nên kiểm thử được bằng dữ
/// liệu ghi lại.
enum OcrAssembler {
    /// - Parameters:
    ///   - base: lượt chính (tự nhận diện ngôn ngữ hoặc theo ngôn ngữ người dùng chọn).
    ///   - cjk: lượt chuyên chữ Hán/Nhật/Hàn (nil nếu không chạy).
    ///   - ruby: các vùng phiên âm đã xoá trước lượt CJK.
    ///   - pixels: điểm ảnh của ảnh (để xét màu nền, màu chữ, nét chữ); nil = chỉ xét hình học.
    static func assemble(base: [OcrLine], cjk: [OcrLine]?, ruby: [CGRect] = [], pixels: PixelBuffer? = nil) -> OcrAssembly {
        let probe = pixels.map { StyleProbe($0) }
        let lines = OcrMerger.merge(base: base, cjk: cjk, ruby: ruby, probe: probe)
        let paragraphs = ParagraphBuilder.build(lines, canJoin: { above, below in
            // Hai dòng trên hai nền khác màu (băng tiêu đề đỏ, thân bài nền vàng) là hai đoạn
            if let probe = probe, probe.backgroundsDiffer(above.rect, below.rect) { return false }
            return !LineStyleRules.capsBreak(above.text, below.text)
        })
        let blocks = paragraphs
            .filter { ParagraphBuilder.isTranslatable($0.text) }
            .map { p -> OcrBlock in
                let rect = OcrMerger.hasCjkLetter(p.text) ? coveringRuby(p.rect, ruby: ruby) : p.rect
                return OcrBlock(text: p.text, rect: rect, lines: p.lines)
            }
        return OcrAssembly(lines: lines, blocks: blocks)
    }

    /// Phiên âm in nhỏ ngay phía trên một đoạn chữ Hán là cách đọc của chính đoạn đó: nới khung
    /// của đoạn để bản dịch che luôn phần phiên âm (không để lại nửa dòng phiên âm lơ lửng).
    static func coveringRuby(_ rect: CGRect, ruby: [CGRect]) -> CGRect {
        var out = rect
        for r in ruby where r.width > 0 && r.height > 0 {
            let shared = min(rect.maxX, r.maxX) - max(rect.minX, r.minX)
            if shared < 0.5 * r.width { continue }
            let gap = rect.minY - r.maxY
            if r.midY < rect.minY, gap <= 0.6 * r.height {
                out = out.union(r)
            }
        }
        return out
    }
}
