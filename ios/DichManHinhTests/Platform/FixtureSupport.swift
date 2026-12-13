import UIKit
import XCTest
@testable import DichManHinh

/// Nơi ghi báo cáo của kiểm thử để đọc lại trên CI: thư mục Documents/dmh-report của ứng dụng chủ
/// trong Simulator và, nếu có, thư mục nêu trong biến môi trường DMH_REPORT_DIR.
enum TestReport {
    static let directories: [URL] = {
        var out: [URL] = []
        if let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
            out.append(docs.appendingPathComponent("dmh-report", isDirectory: true))
        }
        if let path = ProcessInfo.processInfo.environment["DMH_REPORT_DIR"], !path.isEmpty {
            out.append(URL(fileURLWithPath: path, isDirectory: true))
        }
        for url in out {
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }
        return out
    }()

    static func write(_ name: String, lines: [String]) {
        write(name, data: Data((lines.joined(separator: "\n") + "\n").utf8))
        for line in lines {
            print("BAOCAO[\(name)] \(line)")
        }
    }

    static func write(_ name: String, data: Data) {
        for dir in directories {
            try? data.write(to: dir.appendingPathComponent(name), options: .atomic)
        }
    }

    /// Lưu ảnh dạng JPEG nhỏ (dưới ~280 KB) để xem lại bố cục.
    static func writeImage(_ name: String, _ image: UIImage) {
        let attempts: [(side: CGFloat, quality: CGFloat)] = [(1100, 0.6), (1000, 0.5), (900, 0.45), (800, 0.4), (640, 0.35)]
        for attempt in attempts {
            guard let data = ImageUtils.jpeg(image, maxSide: attempt.side, quality: attempt.quality) else { continue }
            if data.count <= 280_000 || attempt.side == 640 {
                write(name, data: data)
                return
            }
        }
    }
}

/// Ảnh mẫu (chép từ bộ kiểm thử của bản Android) và kết quả nhận dạng chữ thật bằng Vision.
enum Fixtures {
    static let chineseTable = "video_table_zh"
    static let russianText = "video_text_ru"

    /// 12 từ trong bảng tiếng Trung, theo thứ tự hàng.
    static let chineseWords = ["好的", "好吧", "不是", "不對", "沒有", "可以", "謝謝", "不要", "不想", "真的", "不用", "不行"]

    struct Run {
        let image: CGImage
        let result: OcrResult
        let trace: [String]
        let seconds: Double
    }

    private static var cache: [String: Run] = [:]

    static func image(_ name: String) throws -> CGImage {
        let bundle = Bundle(for: VisionFixtureTests.self)
        let url = try XCTUnwrap(bundle.url(forResource: name, withExtension: "jpg"), "thiếu ảnh mẫu \(name).jpg trong gói kiểm thử")
        let ui = try XCTUnwrap(UIImage(contentsOfFile: url.path), "không mở được \(name).jpg")
        return try XCTUnwrap(ImageUtils.normalized(ui), "không chuẩn hoá được \(name).jpg")
    }

    /// Nhận dạng chữ trên ảnh mẫu (mỗi ảnh chỉ chạy một lần cho cả bộ kiểm thử) và ghi báo cáo.
    static func run(_ name: String) throws -> Run {
        if let done = cache[name] { return done }
        let cg = try image(name)
        let engine = VisionOcrEngine()
        var trace: [String] = []
        engine.trace = { trace.append($0) }
        let start = Date()
        let result = try engine.recognizeSync(cg, source: Languages.auto)
        let run = Run(image: cg, result: result, trace: trace, seconds: Date().timeIntervalSince(start))
        cache[name] = run
        var report = [
            "ảnh \(name) \(cg.width)x\(cg.height): \(String(format: "%.2f", run.seconds)) giây, "
                + "\(result.blocks.count) khối, unreadable=\(result.unreadable)",
        ]
        report += trace
        report.append("--- khối (\(result.blocks.count))")
        for block in result.blocks {
            report.append("[\(block.lines)] \"\(block.text)\" \(VisionOcrEngine.describe(block.rect))")
        }
        TestReport.write("ocr-\(name).txt", lines: report)
        return run
    }

    /// Mô tả các đoạn sau khi định tuyến ngôn ngữ (để ghi báo cáo).
    static func describe(_ outcome: TranslationOutcome) -> [String] {
        var lines = ["trạng thái \(outcome.status), \(outcome.units.count) đoạn, gửi dịch \(outcome.todoCount), "
            + "lỗi \(outcome.failedCount), vẽ \(outcome.blocks.count) khối, thông báo: \(outcome.message ?? "-")"]
        for unit in outcome.units {
            lines.append("\(unit.lang) \(unit.action.name) [\(unit.lines)] \"\(unit.original)\" "
                + "\(VisionOcrEngine.describe(unit.rect)) -> \(unit.translated.map { "\"\($0)\"" } ?? "-")")
        }
        return lines
    }
}
