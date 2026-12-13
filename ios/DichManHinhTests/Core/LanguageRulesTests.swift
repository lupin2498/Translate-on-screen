import XCTest
@testable import DichManHinh

final class LanguageRulesTests: XCTestCase {
    private func choose(_ text: String, _ hyps: [(String, Double)]) -> String {
        LanguageRules.choose(text: text, hypotheses: hyps.map { (lang: $0.0, p: $0.1) })
    }

    func testScriptWinsForCjk() {
        XCTAssertEqual("zh", choose("謝謝", [("ja", 0.9)]))
        XCTAssertEqual("ja", choose("日本語を勉強します", [("zh-Hans", 0.9)]))
        XCTAssertEqual("ko", choose("안녕하세요", []))
    }

    func testConfidentLatinLanguage() {
        XCTAssertEqual("vi", choose("Không phải", [("vi", 1.0), ("is", 0.0)]))
        XCTAssertEqual("fr", choose("En mélangeant une drill sombre", [("fr", 0.97), ("it", 0.02)]))
        XCTAssertEqual("und", choose("pú dao", [("vi", 0.23), ("cs", 0.18), ("es", 0.14)]))
        XCTAssertEqual("und", choose("OK", []))
        XCTAssertEqual("und", choose("5", [("en", 0.9)]))
    }

    /// Số liệu thật của NLLanguageRecognizer trên ảnh mẫu.
    func testVietnameseOnlyLettersRescueShortPhrases() {
        XCTAssertEqual("vi", choose("xia xỉa", [("vi", 0.30), ("hu", 0.21), ("id", 0.07)]))
        XCTAssertEqual("und", choose("xia xia", [("vi", 0.30), ("hu", 0.21)]), "không có chữ đặc trưng tiếng Việt")
        XCTAssertEqual("it", choose("xiè", [("it", 0.77), ("fr", 0.05), ("vi", 0.04)]))
    }

    func testRussianIsNotMistakenForKazakh() {
        // "Николай Губенко готовился жениться на" -> kk:0.71, ru:0.29
        XCTAssertEqual("ru", choose("Николай Губенко готовился жениться на", [("kk", 0.71), ("ru", 0.29), ("uk", 0.0)]))
        XCTAssertEqual("ru", choose("ПОСТАВЬТЕ ЛАЙК,", [("ru", 0.95), ("kk", 0.05)]))
        XCTAssertEqual("kk", choose("Қазақстан Республикасының әнұраны", [("kk", 0.99), ("ru", 0.01)]))
        XCTAssertEqual("uk", choose("Привіт, як справи? Її їжа", [("uk", 0.9), ("ru", 0.1)]))
        XCTAssertEqual("ru", choose("Привет, как дела", [("uk", 0.55), ("ru", 0.45)]), "không có chữ і/ї/є/ґ")
        XCTAssertEqual("bg", choose("Добър ден, как сте", [("bg", 0.8), ("ru", 0.2)]))
        XCTAssertEqual("und", choose("Привет", []))
    }

    func testMixedCyrillicAndLatinFollowsDominantScript() {
        XCTAssertEqual("ru", choose("Николай Губенко iPhone", [("ru", 0.6), ("en", 0.4)]))
        XCTAssertEqual("en", choose("The quick brown fox и", [("en", 0.9), ("ru", 0.1)]))
    }
}

final class PixelBufferTests: XCTestCase {
    /// Ảnh giả: nền `bg`, có các "nét chữ" màu `ink` chiếm khoảng 25% diện tích.
    private func buffer(width: Int, height: Int, bg: RGB, ink: RGB) -> PixelBuffer {
        var data = [UInt8](repeating: 255, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let c = (x % 4 == 0) ? ink : bg
                let o = (y * width + x) * 4
                data[o] = UInt8(c.r)
                data[o + 1] = UInt8(c.g)
                data[o + 2] = UInt8(c.b)
            }
        }
        return PixelBuffer(width: width, height: height, bytesPerRow: width * 4, data: data)
    }

    func testBackgroundWinsOverTextStrokes() {
        let px = buffer(width: 203, height: 91, bg: RGB(250, 240, 120), ink: RGB(200, 20, 20))
        XCTAssertEqual(RGB(250, 240, 120), px.dominantColor(in: CGRect(x: 10, y: 10, width: 150, height: 60)))
        XCTAssertEqual(RGB(250, 240, 120), px.dominantColor(in: CGRect(x: -50, y: -50, width: 500, height: 500)))
    }

    func testOutOfBoundsRect() {
        let px = buffer(width: 50, height: 50, bg: .white, ink: .black)
        XCTAssertNil(px.dominantColor(in: CGRect(x: 60, y: 60, width: 10, height: 10)))
        XCTAssertNil(px.dominantColor(in: CGRect(x: 10, y: 10, width: 0, height: 0)))
    }

    func testBlend() {
        XCTAssertEqual(RGB(255, 255, 255), RGB.white.blended(over: .black, alpha: 1))
        XCTAssertEqual(RGB(0, 0, 0), RGB.white.blended(over: .black, alpha: 0))
        XCTAssertEqual(RGB(128, 128, 128), RGB.white.blended(over: .black, alpha: 0.5))
    }
}
