import CoreGraphics
import Foundation
import Vision

/// Kết quả bước nhận dạng chữ trên một ảnh.
struct OcrResult {
    /// Các khối chữ (đoạn văn, ô bảng), toạ độ pixel của ảnh.
    var blocks: [OcrBlock]
    /// Có thấy chữ nhưng không đọc ra được nội dung nào đáng dịch.
    var unreadable: Bool
}

protocol OcrRecognizing {
    func recognize(_ image: CGImage, source: String) async throws -> OcrResult
}

/// Nhận dạng chữ bằng Vision (trên máy, không cần mạng).
///
/// Một lượt Vision không đọc tốt mọi hệ chữ cùng lúc, nên chạy nhiều lượt rồi hợp nhất:
/// 1. Lượt chính "tự nhận diện ngôn ngữ": đọc tốt chữ La-tinh có dấu (tiếng Việt), chữ Kirin...
/// 2. Nếu lượt chính thấy chữ Hán/kana/hangul: thêm một lượt chuyên cho nhóm chữ đó (Trung, Nhật
///    hoặc Hàn). Chữ CJK lấy từ lượt chuyên, phần còn lại lấy từ lượt chính (`OcrMerger`).
/// 3. Chữ Hán có phiên âm (pinyin/furigana) in nhỏ phía trên bị đọc sai: tìm dải phiên âm theo điểm
///    ảnh (`RubyFinder`), xoá đi trên một bản sao rồi mới chạy lượt chuyên.
final class VisionOcrEngine: OcrRecognizing {
    /// Nhóm chữ CJK cần một lượt nhận dạng riêng.
    enum CjkGroup: String {
        case chinese, japanese, korean

        var languages: [String] {
            switch self {
            case .chinese: return ["zh-Hans", "zh-Hant"]
            case .japanese: return ["ja-JP"]
            case .korean: return ["ko-KR"]
            }
        }
    }

    /// Số lượt chuyên CJK tối đa (mỗi lượt sau xoá thêm phiên âm vừa lộ ra).
    private static let maxCjkPasses = 3

    private let queue = DispatchQueue(label: "com.dichmanhinh.ocr", qos: .userInitiated)

    /// Nhận thông tin từng bước (kiểm thử, dò lỗi).
    var trace: ((String) -> Void)?

    func recognize(_ image: CGImage, source: String) async throws -> OcrResult {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                do {
                    continuation.resume(returning: try self.recognizeSync(image, source: source))
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    /// Các ngôn ngữ Vision đọc được ở mức chính xác trên máy này.
    static func supportedLanguages() -> [String] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        return (try? request.supportedRecognitionLanguages()) ?? []
    }

    /// Mã ngôn ngữ Vision ứng với ngôn ngữ nguồn người dùng chọn (nil: không có, dùng tự nhận diện).
    static func visionLanguage(for source: String, supported: [String]) -> String? {
        let base = LangRouting.base(source)
        let lower = source.lowercased()
        let wanted: [String]
        switch base {
        case "zh":
            wanted = lower.contains("tw") || lower.contains("hant") || lower.contains("hk")
                ? ["zh-Hant", "zh-Hans"] : ["zh-Hans", "zh-Hant"]
        case "pt": wanted = ["pt-BR", "pt-PT"]
        case "en": wanted = ["en-US", "en-GB"]
        default: wanted = []
        }
        for w in wanted where supported.contains(w) { return w }
        // Mã dạng "vi-VT", "ru-RU": so theo phần ngôn ngữ
        return supported.first { $0.split(separator: "-").first.map { String($0).lowercased() } == base }
    }

    static func forcedGroup(_ source: String) -> CjkGroup? {
        switch LangRouting.base(source) {
        case "zh": return .chinese
        case "ja": return .japanese
        case "ko": return .korean
        default: return nil
        }
    }

    /// Nhóm chữ CJK có mặt trong kết quả của lượt chính.
    static func detectGroup(_ lines: [OcrLine]) -> CjkGroup? {
        var han = 0
        var kana = 0
        var hangul = 0
        for line in lines {
            for c in line.text {
                if c.isHan { han += 1 } else if c.isKana { kana += 1 } else if c.isHangul { hangul += 1 }
            }
        }
        if kana >= 2, kana >= hangul { return .japanese }
        if hangul >= 2 { return .korean }
        if han >= 1 { return .chinese }
        return nil
    }

    func recognizeSync(_ image: CGImage, source: String) throws -> OcrResult {
        let supported = Self.supportedLanguages()
        let auto = source == Languages.auto
        var group = auto ? nil : Self.forcedGroup(source)

        // Lượt chính
        var base: [OcrLine]
        if !auto, group == nil, let lang = Self.visionLanguage(for: source, supported: supported) {
            let languages = lang == "en-US" ? [lang] : [lang, "en-US"].filter { supported.contains($0) || $0 == lang }
            base = try pass(image, languages: languages, auto: false)
            trace?("lượt \(languages.joined(separator: "+")): \(base.count) dòng")
        } else {
            base = try pass(image, languages: [], auto: true)
            trace?("lượt tự nhận diện: \(base.count) dòng")
        }
        if group == nil, auto || Self.visionLanguage(for: source, supported: supported) == nil {
            group = Self.detectGroup(base)
        }

        // Điểm ảnh của ảnh: để xoá phiên âm trước lượt CJK và xét màu nền, nét chữ khi ghép dòng
        var pixels = CGImagePixels.buffer(from: image)

        // Lượt chuyên CJK, có xoá phiên âm
        var cjk: [OcrLine]?
        var ruby: [CGRect] = []
        if let g = group {
            let languages = g.languages.filter { supported.isEmpty || supported.contains($0) }
            if !languages.isEmpty {
                let result = try cjkPasses(image, pixels: &pixels, languages: languages, candidates: base)
                cjk = result.lines
                ruby = result.ruby
                trace?("lượt \(g.rawValue): \(cjk?.count ?? 0) dòng, \(ruby.count) vùng phiên âm")
            }
        }

        let assembly = OcrAssembler.assemble(base: base, cjk: cjk, ruby: ruby, pixels: pixels)
        if let trace = trace {
            for l in base { trace("  chính: \(Self.describe(l))") }
            for l in cjk ?? [] { trace("  cjk: \(Self.describe(l))") }
            for r in ruby { trace("  phiên âm: \(Self.describe(r))") }
            for l in assembly.lines { trace("  dòng: \"\(l.text)\" \(Self.describe(l.rect))") }
        }
        let sawSomething = !base.isEmpty || !(cjk ?? []).isEmpty
        return OcrResult(blocks: assembly.blocks, unreadable: assembly.blocks.isEmpty && sawSomething)
    }

    /// Chạy lượt chuyên CJK; trước mỗi lượt, xoá các dải phiên âm tìm được quanh những dòng có chữ
    /// Hán của lượt trước (lượt đầu dùng dòng của lượt chính). Dừng khi không còn phiên âm mới.
    /// - Parameter pixels: điểm ảnh của ảnh; khi trả về, các vùng phiên âm đã được tô màu nền.
    private func cjkPasses(
        _ image: CGImage, pixels: inout PixelBuffer?, languages: [String], candidates: [OcrLine]
    ) throws -> (lines: [OcrLine], ruby: [CGRect]) {
        var current = image
        var ruby: [CGRect] = []
        var lines: [OcrLine] = []
        var pending = candidates
        for round in 0..<Self.maxCjkPasses {
            var found = 0
            if var px = pixels {
                for line in pending where line.text.contains(where: { $0.isHan }) {
                    for f in RubyFinder.find(in: px, line: line.rect) {
                        px.fill(f.ruby, with: f.background)
                        ruby.append(f.ruby)
                        found += 1
                    }
                }
                if found > 0 {
                    pixels = px
                    if let masked = CGImagePixels.image(from: px) { current = masked }
                }
            }
            if round > 0, found == 0 { break }
            lines = try pass(current, languages: languages, auto: false)
            trace?("  lượt CJK \(round + 1): xoá thêm \(found) vùng phiên âm, đọc được \(lines.count) dòng")
            pending = lines
        }
        return (lines, ruby)
    }

    /// Một lượt nhận dạng của Vision.
    private func pass(_ image: CGImage, languages: [String], auto: Bool) throws -> [OcrLine] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        if !languages.isEmpty { request.recognitionLanguages = languages }
        request.automaticallyDetectsLanguage = auto
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        try handler.perform([request])
        let size = CGSize(width: image.width, height: image.height)
        var out: [OcrLine] = []
        for observation in request.results ?? [] {
            guard let best = observation.topCandidates(1).first else { continue }
            let text = best.string
            if text.isBlank { continue }
            let rect = Self.pixelRect(observation.boundingBox, size)
            if rect.width < 1 || rect.height < 1 { continue }
            let ranges = OcrMerger.tokenRanges(text)
            var raw: [CGRect?] = []
            if ranges.count > 1 {
                raw = ranges.map { range -> CGRect? in
                    guard let box = try? best.boundingBox(for: range) else { return nil }
                    let r = Self.pixelRect(box.boundingBox, size)
                    // Khung từ phải nằm trong (hoặc sát) khung dòng, nếu không thì coi như không có
                    let limit = rect.insetBy(dx: -0.25 * rect.height, dy: -0.5 * rect.height)
                    return r.width >= 1 && r.height >= 1 && limit.contains(CGPoint(x: r.midX, y: r.midY)) ? r : nil
                }
            } else {
                raw = ranges.map { _ -> CGRect? in rect }
            }
            let tokens = OcrMerger.tokens(text, ranges, raw: raw, line: rect)
            out.append(OcrLine(text: text, rect: rect, confidence: best.confidence, tokens: tokens))
        }
        return out
    }

    /// Đổi khung chuẩn hoá của Vision (gốc dưới-trái, 0...1) sang pixel với gốc trên-trái.
    static func pixelRect(_ box: CGRect, _ size: CGSize) -> CGRect {
        CGRect(x: box.minX * size.width, y: (1 - box.maxY) * size.height,
               width: box.width * size.width, height: box.height * size.height)
    }

    static func describe(_ r: CGRect) -> String {
        "(\(Int(r.minX.rounded())),\(Int(r.minY.rounded())),\(Int(r.width.rounded())),\(Int(r.height.rounded())))"
    }

    static func describe(_ line: OcrLine) -> String {
        let tokens = line.tokens.map { "\($0.text)@\(Int($0.rect.minX.rounded()))-\(Int($0.rect.maxX.rounded()))" }
        return "\"\(line.text)\" \(line.confidence) \(describe(line.rect)) [\(tokens.joined(separator: " "))]"
    }
}

/// Chuyển đổi giữa `CGImage` và `PixelBuffer`.
enum CGImagePixels {
    /// Điểm ảnh RGBA của ảnh (hàng đầu là hàng trên cùng).
    static func buffer(from image: CGImage) -> PixelBuffer? {
        let width = image.width
        let height = image.height
        guard width > 0, height > 0 else { return nil }
        let bytesPerRow = width * 4
        var data = [UInt8](repeating: 0, count: bytesPerRow * height)
        let drawn: Bool = data.withUnsafeMutableBytes { raw -> Bool in
            guard let base = raw.baseAddress,
                  let ctx = CGContext(
                      data: base, width: width, height: height, bitsPerComponent: 8, bytesPerRow: bytesPerRow,
                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
            else { return false }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return drawn ? PixelBuffer(width: width, height: height, bytesPerRow: bytesPerRow, data: data) : nil
    }

    static func image(from buffer: PixelBuffer) -> CGImage? {
        guard let provider = CGDataProvider(data: Data(buffer.data) as CFData) else { return nil }
        return CGImage(
            width: buffer.width, height: buffer.height, bitsPerComponent: 8, bitsPerPixel: 32,
            bytesPerRow: buffer.bytesPerRow, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }
}
