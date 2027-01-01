import XCTest

/// Làm đúng các bước trong hướng dẫn cài Phím tắt, trên giao diện tiếng Việt, rồi chạy Phím tắt vừa tạo.
/// Mỗi bước lưu một ảnh và cây giao diện vào OUT_DIR để đối chiếu với hướng dẫn.
final class ShortcutUITests: XCTestCase {
    private let env = ProcessInfo.processInfo.environment
    private lazy var out = env["OUT_DIR"] ?? "/tmp/phimtat"
    private lazy var page = env["PAGE_URL"] ?? "http://localhost:8123/#"
    private let app = XCUIApplication(bundleIdentifier: "com.apple.shortcuts")
    private let board = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    private var step = 0

    override func setUp() { continueAfterFailure = true }

    private func log(_ text: String) {
        let line = text + "\n"
        let path = out + "/steps.log"
        if let h = FileHandle(forWritingAtPath: path) { h.seekToEndOfFile(); h.write(Data(line.utf8)); h.closeFile() }
        else { try? line.write(toFile: path, atomically: true, encoding: .utf8) }
    }

    private func note(_ name: String, tree: Bool = true) {
        step += 1
        let tag = String(format: "%02d-%@", step, name)
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(out)/\(tag).png"))
        if tree {
            // Chỉ giữ những dòng có chữ người dùng thấy được
            let lines = app.debugDescription.components(separatedBy: "\n").filter { $0.contains("label: ") || $0.contains("value: ") }
            try? ("== \(tag)\n" + lines.map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: "\n") + "\n")
                .write(toFile: "\(out)/\(tag).txt", atomically: true, encoding: .utf8)
        }
        log("[\(tag)]")
    }

    private func find(_ label: String, contains: Bool = false, in root: XCUIApplication? = nil, timeout: TimeInterval = 6, last: Bool = false) -> XCUIElement? {
        let p = NSPredicate(format: contains ? "label CONTAINS[c] %@ OR placeholderValue CONTAINS[c] %@ OR value CONTAINS[c] %@"
                                             : "label ==[c] %@ OR placeholderValue ==[c] %@ OR value ==[c] %@", label, label, label)
        let end = Date().addingTimeInterval(timeout)
        repeat {
            let all = (root ?? app).descendants(matching: .any).matching(p).allElementsBoundByIndex.filter { $0.exists && $0.isHittable }
            if let e = last ? all.last : all.first { return e }
            usleep(300_000)
        } while Date() < end
        return nil
    }

    @discardableResult
    private func tap(_ labels: [String], contains: Bool = false, timeout: TimeInterval = 6, last: Bool = false) -> Bool {
        let end = Date().addingTimeInterval(timeout)
        repeat {
            for l in labels {
                if let e = find(l, contains: contains, timeout: 0.1, last: last) { e.tap(); log("chạm “\(l)”"); return true }
            }
            usleep(300_000)
        } while Date() < end
        log("KHÔNG THẤY \(labels)")
        return false
    }

    /// Bước "tìm và thêm" trong hướng dẫn: gõ tên tác vụ vào ô tìm kiếm rồi chạm vào kết quả.
    private func addAction(_ name: String) {
        let field = app.searchFields["Tìm kiếm tác vụ"].firstMatch
        guard field.waitForExistence(timeout: 10) else { log("KHÔNG THẤY ô tìm kiếm"); note("khong-co-o-tim-\(name)"); return }
        field.tap()
        sleep(1)
        let tutorial = app.buttons["Tiếp tục"].firstMatch
        if tutorial.exists && tutorial.isHittable { tutorial.tap(); sleep(1) }
        let clear = app.buttons["Xóa văn bản"].firstMatch
        if clear.exists && clear.isHittable { clear.tap() }
        field.typeText(name)
        // Kết quả là mọi thứ mang đúng tên đó, trừ chính ô tìm kiếm và những tác vụ đã thêm phía sau bảng tìm
        let p = NSPredicate(format: "label ==[c] %@ AND elementType != %lu", name, XCUIElement.ElementType.searchField.rawValue)
        let end = Date().addingTimeInterval(firstSearch ? 90 : 12)
        firstSearch = false
        var hit: XCUIElement?
        repeat {
            hit = app.descendants(matching: .any).matching(p).allElementsBoundByIndex.first { $0.isHittable && $0.frame.minY > field.frame.maxY }
            if hit == nil { usleep(500_000) }
        } while hit == nil && Date() < end
        note("tim-\(name)")
        guard let found = hit else { log("KHÔNG THẤY tác vụ \(name)"); return }
        found.tap()
        log("thêm “\(name)”")
        sleep(2)
        note("da-them-\(name)")
    }
    private var firstSearch = true

    /// Nút Xong trên bàn phím (không phải nút Xong ở góc trên, nút đó đóng trình sửa).
    private func closeKeyboard() {
        let all = app.buttons.matching(NSPredicate(format: "label ==[c] %@", "Xong")).allElementsBoundByIndex
        if let b = all.last(where: { $0.isHittable && $0.frame.minY > 300 }) { b.tap(); log("chạm “Xong” trên bàn phím") }
    }

    private func list(_ key: String) -> [String] { (env[key] ?? "").split(separator: "|").map(String.init) }
    private var runSeconds: Double { Double(env["RUN_SECONDS"] ?? "") ?? 22 }

    private func open(_ url: String) {
        if #available(iOS 16.4, *) { XCUIDevice.shared.system.open(URL(string: url)!) }
    }

    private func startShortcut(_ name: String) {
        log("== chạy \(name) \(Date())")
        open("shortcuts://run-shortcut?name=" + name.addingPercentEncoding(withAllowedCharacters: .alphanumerics)!)
    }

    /// Bấm đồng ý ở các hộp hỏi quyền hiện ra trong khoảng thời gian cho trước.
    private func agree(_ name: String, seconds: Double) {
        let labels = ["Always Allow", "Luôn cho phép", "Allow", "Cho phép"]
        let hosts = [board, app, XCUIApplication(bundleIdentifier: "com.apple.ShortcutsUI")]
        let end = Date().addingTimeInterval(seconds)
        var seen = 0
        var settled = false
        // Sau "Luôn cho phép" không còn hộp hỏi nào: thôi dò giao diện để không làm chậm Safari
        while Date() < end && !settled {
            for host in hosts where host.state != .notRunning && host.state != .unknown {
                for label in labels {
                    let b = host.buttons[label].firstMatch
                    guard b.exists else { continue }
                    seen += 1
                    note("hoi-quyen-\(name)-\(seen)", tree: false)
                    b.tap()
                    log("bấm “\(label)” \(Date())")
                    if label == "Always Allow" || label == "Luôn cho phép" { settled = true }
                }
            }
            usleep(400_000)
        }
        while Date() < end { usleep(200_000) }
    }

    /// Chạy các Phím tắt có sẵn (RUN="tên|tên"), bấm đồng ý ở hộp hỏi quyền lần đầu.
    func testChayPhimTat() throws {
        try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        for name in list("RUN") {
            startShortcut(name)
            agree(name, seconds: runSeconds)
            note("sau-khi-chay-\(name)", tree: false)
        }
    }

    /// Phím tắt (có chờ vài giây) chụp các màn hình mẫu đang mở trong Safari: SCREENS="ru_chat|zh_chat".
    func testManHinhMau() throws {
        for name in list("SCREENS") {
            startShortcut(env["WAITING"] ?? "Cho roi dich")
            sleep(2)
            open("http://localhost:8123/screens.html?\(name)")
            sleep(3)
            note("man-hinh-\(name)", tree: false)
            sleep(UInt32(runSeconds))
            note("da-dich-\(name)", tree: false)
        }
    }

    /// Chạy Phím tắt từ màn hình chính (tìm trong Spotlight), gần với cách AssistiveTouch chạy: không mở ứng dụng Phím tắt.
    func testTuManHinhChinh() throws {
        for name in list("SPOTLIGHT") {
            XCUIDevice.shared.press(.home)
            sleep(2)
            board.swipeDown()
            sleep(2)
            let field = board.textFields.firstMatch.exists ? board.textFields.firstMatch : board.searchFields.firstMatch
            guard field.waitForExistence(timeout: 5) else { note("khong-co-spotlight"); continue }
            field.typeText(name)
            sleep(4)
            note("spotlight-\(name)", tree: false)
            let p = NSPredicate(format: "label BEGINSWITH[c] %@ AND elementType != %lu AND elementType != %lu", name,
                                XCUIElement.ElementType.textField.rawValue, XCUIElement.ElementType.searchField.rawValue)
            guard let hit = board.descendants(matching: .any).matching(p).allElementsBoundByIndex.last(where: { $0.isHittable }) else {
                log("KHÔNG THẤY \(name) trong Spotlight")
                try? board.debugDescription.write(toFile: out + "/spotlight.txt", atomically: true, encoding: .utf8)
                continue
            }
            hit.tap()
            log("== chạy \(name) từ màn hình chính \(Date())")
            agree("spotlight-" + name, seconds: runSeconds)
            note("sau-spotlight-\(name)", tree: false)
        }
    }

    /// Mở một Phím tắt có sẵn trong trình sửa, mở rộng từng tác vụ: ảnh đối chiếu cho hướng dẫn.
    func testXemPhimTat() throws {
        try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        open("shortcuts://open-shortcut?name=" + (env["OPEN"] ?? "Dich man hinh").addingPercentEncoding(withAllowedCharacters: .alphanumerics)!)
        sleep(8)
        note("trinh-sua")
        for k in 0..<6 {
            guard let more = app.buttons.matching(NSPredicate(format: "label ==[c] %@", "Hiển thị thêm")).allElementsBoundByIndex.first(where: { $0.isHittable }) else { break }
            more.tap()
            sleep(1)
            log("mở rộng lần \(k + 1)")
        }
        note("mo-rong")
        app.swipeUp()
        sleep(1)
        note("cuon-xuong")
    }

    func testTaoPhimTat() throws {
        try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        app.launch()
        sleep(5)
        tap(["Tiếp tục"], timeout: 2)
        note("mo-ung-dung")
        tap(["Tạo phím tắt", "Phím tắt mới", "Thêm"], timeout: 5)
        sleep(3)
        note("trinh-sua-trong")
        for name in ["Chụp ảnh màn hình", "Định cỡ lại hình ảnh", "Chuyển đổi hình ảnh", "Mã hóa Base64", "URL", "Mở URL"] { addAction(name) }

        // Chiều rộng 828
        if let w = find("640", contains: true, timeout: 4) {
            w.tap(); sleep(1); note("sua-chieu-rong")
            let box = app.textFields.allElementsBoundByIndex.last { $0.isHittable }
            if let old = box?.value as? String { app.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: max(4, old.count))) }
            app.typeText("828"); sleep(1); closeKeyboard(); sleep(1); note("da-sua-chieu-rong")
        } else { log("KHÔNG THẤY 640") }

        // Mở rộng từng tác vụ để thấy Chất lượng và Dấu xuống dòng
        for k in 0..<4 {
            guard let more = app.buttons.matching(NSPredicate(format: "label ==[c] %@", "Hiển thị thêm")).allElementsBoundByIndex.first(where: { $0.isHittable }) else { break }
            more.tap(); sleep(1); note("mo-rong-\(k + 1)")
        }
        if let b = find("Mỗi 76 ký tự", contains: true, timeout: 3) {
            b.tap(); sleep(1); note("chon-dau-xuong-dong"); tap(["Không"], timeout: 3); sleep(1); note("da-chon-khong")
        } else { log("KHÔNG THẤY Mỗi 76 ký tự") }

        // Link và biến
        if let u = find("apple.com", contains: true, timeout: 4) {
            u.tap(); sleep(1); app.typeText(page); sleep(1); note("da-go-link")
            tap(["Chọn biến", "Chọn biến ma thuật"], contains: true, timeout: 4); sleep(2); note("chon-bien")
            tap(["Đã mã hóa Base64"], timeout: 4, last: true); sleep(1); note("da-chen-bien")
            closeKeyboard(); sleep(1)
        } else { log("KHÔNG THẤY ô URL") }
        note("xong-phim-tat")
        app.swipeUp(); sleep(1); note("xong-phim-tat-cuoi")

        // Chạy thử ngay trong trình sửa
        tap(["Chạy phím tắt", "Chạy", "Phát"], timeout: 4)
        agree("tu-tao", seconds: 30)
        note("chay-phim-tat-tu-tao", tree: false)
    }
}
