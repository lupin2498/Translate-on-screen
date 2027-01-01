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

    /// Chạm theo toạ độ: phần tử tìm theo thứ tự có thể đổi chỗ giữa lúc tìm và lúc chạm.
    private func tapPoint(_ x: CGFloat, _ y: CGFloat, in root: XCUIApplication? = nil) {
        (root ?? app).coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y)).tap()
    }

    private func tapCentre(_ e: XCUIElement) { let f = e.frame; tapPoint(f.midX, f.midY) }

    /// Bước "tìm và thêm" trong hướng dẫn: gõ tên tác vụ vào ô tìm kiếm rồi chạm vào kết quả.
    private func addAction(_ name: String) {
        // Ô tìm đang thu nhỏ là một hình có nhãn "Tìm kiếm"; iOS 26 là ô tìm thật
        let glass = app.images.matching(identifier: "magnifyingglass").allElementsBoundByIndex.last
        guard let g = glass, g.exists else { log("KHÔNG THẤY ô tìm kiếm"); note("khong-co-o-tim-\(name)"); return }
        tapPoint(g.frame.maxX + 60, g.frame.midY)
        sleep(2)
        for label in ["Tiếp tục", "Xóa văn bản"] {
            let b = app.buttons[label].firstMatch
            if b.exists && b.isHittable { b.tap(); sleep(1) }
        }
        app.typeText(name)
        // Kết quả là mọi thứ mang đúng tên đó, trừ chính ô tìm kiếm
        let p = NSPredicate(format: "label ==[c] %@ AND elementType != %lu", name, XCUIElement.ElementType.searchField.rawValue)
        let end = Date().addingTimeInterval(firstSearch ? 90 : 12)
        firstSearch = false
        var at: CGRect?
        repeat {
            sleep(1)
            at = app.descendants(matching: .any).matching(p).allElementsBoundByIndex.map { $0.frame }.first { $0.minY > 110 && $0.maxY < 520 && $0.width > 10 }
        } while at == nil && Date() < end
        note("tim-\(name)", tree: false)
        guard let f = at else { log("KHÔNG THẤY tác vụ \(name)"); return }
        tapPoint(f.midX, f.midY)
        log("thêm “\(name)”")
        sleep(2)
        note("da-them-\(name)", tree: false)
    }
    private var firstSearch = true

    /// Khung của một tác vụ trong trình sửa, nhận theo phần đầu câu mô tả ("Mã hóa, …").
    private func action(_ start: String) -> CGRect? {
        app.otherElements.matching(NSPredicate(format: "label BEGINSWITH %@", start)).allElementsBoundByIndex.map { $0.frame }.first { $0.height > 20 }
    }

    /// Nút Xong trên bàn phím (không phải nút Xong ở góc trên, nút đó đóng trình sửa).
    private func closeKeyboard() {
        let all = app.buttons.matching(NSPredicate(format: "label ==[c] %@", "Xong")).allElementsBoundByIndex.map { $0.frame }
        if let f = all.last(where: { $0.minY > 300 }) { tapPoint(f.midX, f.midY); log("chạm “Xong” trên bàn phím"); sleep(1) }
    }

    /// Mở rộng hai tác vụ có mũi tên: Chất lượng của JPEG và Dấu xuống dòng của Base64.
    private func expandOptions() {
        if let f = action("Chuyển đổi ,") { tapPoint(f.minX + 0.277 * f.width, f.minY + 0.83 * f.height); sleep(2); note("mo-rong-jpeg") } else { log("KHÔNG THẤY tác vụ Chuyển đổi") }
        let slider = app.sliders.firstMatch
        if slider.exists { log("thanh trượt: \(slider.label) = \(slider.value ?? "")"); slider.adjust(toNormalizedSliderPosition: 0.5); sleep(1); note("chat-luong-giua", tree: false) } else { log("KHÔNG THẤY thanh Chất lượng") }
        if let f = action("Mã hóa,") { tapPoint(f.minX + 0.288 * f.width, f.minY + 0.83 * f.height); sleep(2); note("mo-rong-base64") } else { log("KHÔNG THẤY tác vụ Mã hóa") }
        if let b = find("Mỗi 76 ký tự", contains: true, timeout: 3) {
            tapCentre(b); sleep(2); note("chon-dau-xuong-dong")
            if let none = find("Không", timeout: 4, last: true) { tapCentre(none); sleep(1); log("chọn Không") } else { log("KHÔNG THẤY “Không”") }
            note("da-chon-khong")
        } else { log("KHÔNG THẤY Mỗi 76 ký tự") }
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

    /// Mở một Phím tắt có sẵn trong trình sửa, mở rộng các tác vụ rồi chạm vào link: ảnh đối chiếu cho hướng dẫn.
    func testXemPhimTat() throws {
        try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        open("shortcuts://open-shortcut?name=" + (env["OPEN"] ?? "Dịch màn hình").addingPercentEncoding(withAllowedCharacters: .alphanumerics)!)
        sleep(8)
        note("trinh-sua")
        app.swipeUp()
        sleep(1)
        note("cuon-xuong", tree: false)
        app.swipeDown()
        sleep(1)
        expandOptions()
        if let u = find("Translate-on-screen", contains: true, timeout: 4) { tapCentre(u); sleep(3); note("sua-link") } else { log("KHÔNG THẤY link") }
    }

    /// Làm đúng hướng dẫn từ đầu tới cuối rồi chạy Phím tắt vừa tạo.
    func testTaoPhimTat() throws {
        try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        app.launch()
        sleep(5)
        note("mo-ung-dung")
        tap(["Tạo phím tắt", "Phím tắt mới", "Thêm"], timeout: 5)
        sleep(3)
        note("trinh-sua-trong")
        for name in ["Chụp ảnh màn hình", "Định cỡ lại hình ảnh", "Chuyển đổi hình ảnh", "Mã hóa Base64", "URL", "Mở URL"] { addAction(name) }
        note("du-tac-vu")

        // Chiều rộng: chạm 640, xoá, gõ 828
        if let f = action("Định cỡ lại ,") {
            tapPoint(f.minX + 0.11 * f.width, f.minY + 0.83 * f.height)
            sleep(2)
            note("sua-chieu-rong")
            app.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 4) + "828")
            sleep(1)
            closeKeyboard()
            note("da-sua-chieu-rong", tree: false)
        } else { log("KHÔNG THẤY tác vụ Định cỡ lại") }

        expandOptions()

        // Link và biến: ô link nằm trong tác vụ ngay dưới Mã hóa
        app.swipeUp()
        sleep(1)
        note("truoc-khi-go-link")
        if let u = find("apple.com", contains: true, timeout: 4) { tapCentre(u) }
        else if let f = app.otherElements.matching(NSPredicate(format: "label ==[c] %@", "URL")).allElementsBoundByIndex.map({ $0.frame }).first(where: { $0.height > 20 }) { tapPoint(f.minX + 0.35 * f.width, f.midY) }
        else { log("KHÔNG THẤY ô link") }
        sleep(2)
        note("o-link")
        app.typeText(page)
        sleep(1)
        note("da-go-link")
        if let v = find("Chọn biến", contains: true, timeout: 4) { tapCentre(v); log("chạm “\(v.label)”") } else { log("KHÔNG THẤY Chọn biến") }
        sleep(3)
        note("chon-bien")
        if let v = find("Đã mã hóa Base64", timeout: 4, last: true) { tapCentre(v); log("chọn biến “\(v.label)”") } else { log("KHÔNG THẤY biến") }
        sleep(2)
        closeKeyboard()
        note("da-chen-bien")

        // Đổi tên: chạm tên ở đầu màn hình
        if let t = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Menu Tác vụ")).allElementsBoundByIndex.first {
            tapCentre(t)
            sleep(2)
            note("menu-ten")
            if tap(["Đổi tên"], timeout: 4) {
                sleep(2)
                app.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 30) + "Dịch màn hình\n")
                sleep(1)
                closeKeyboard()
                note("da-doi-ten")
            }
        } else { log("KHÔNG THẤY tên phím tắt") }

        // Chạy thử ngay trong trình sửa
        tap(["Chạy phím tắt", "phát", "Chạy"], timeout: 4)
        agree("tu-tao", seconds: 45)
        note("chay-phim-tat-tu-tao", tree: false)
        app.activate()
        sleep(2)
        tap(["Xong", "Quay lại"], timeout: 4)
        sleep(2)
        note("thu-vien")
    }

    /// Cài đặt > Trợ năng > Cảm ứng > AssistiveTouch: bật nút nổi, gắn "Chạm một lần" vào Phím tắt, rồi bấm nút nổi thật.
    func testNutNoi() throws {
        try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        settings.launch()
        sleep(4)
        func go(_ labels: [String]) -> Bool {
            for k in 0..<8 {
                let p = NSPredicate(format: "label IN %@", labels)
                if let e = settings.descendants(matching: .any).matching(p).allElementsBoundByIndex.first(where: { $0.isHittable }) { e.tap(); log("vào “\(labels[0])”"); sleep(2); return true }
                if k < 7 { settings.swipeUp(); sleep(1) }
            }
            log("KHÔNG THẤY \(labels)")
            return false
        }
        func look(_ name: String) {
            step += 1
            let tag = String(format: "%02d-%@", step, name)
            try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(out)/\(tag).png"))
            let lines = settings.debugDescription.components(separatedBy: "\n").filter { $0.contains("label: ") }
            try? ("== \(tag)\n" + lines.map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: "\n") + "\n").write(toFile: "\(out)/\(tag).txt", atomically: true, encoding: .utf8)
            log("[\(tag)]")
        }
        guard go(["Trợ năng", "Accessibility"]) else { look("cai-dat"); return }
        look("tro-nang")
        guard go(["Cảm ứng", "Touch"]) else { look("khong-co-cam-ung"); return }
        look("cam-ung")
        guard go(["AssistiveTouch"]) else { look("khong-co-assistivetouch"); return }
        look("assistivetouch")
        let toggle = settings.switches.firstMatch
        if toggle.exists && (toggle.value as? String) != "1" { toggle.tap(); sleep(2); look("da-bat") }
        guard go(["Chạm một lần", "Single-Tap"]) else { look("khong-co-cham-mot-lan"); return }
        look("cham-mot-lan")
        guard go([env["NAME"] ?? "Dịch màn hình"]) else { look("khong-co-phim-tat"); return }
        look("da-chon")
        // Mở một màn hình tiếng nước ngoài trong Safari rồi bấm nút nổi
        open("http://localhost:8123/screens.html?" + (env["SCREEN"] ?? "ru_chat"))
        sleep(5)
        note("truoc-khi-bam-nut-noi", tree: false)
        try? board.debugDescription.write(toFile: out + "/nut-noi.txt", atomically: true, encoding: .utf8)
        if let b = board.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@ OR identifier CONTAINS[c] %@", "AssistiveTouch", "AssistiveTouch")).allElementsBoundByIndex.first {
            let f = b.frame
            log("nút nổi ở \(f)")
            board.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: f.midX, dy: f.midY)).tap()
        } else { log("KHÔNG THẤY nút nổi") }
        agree("nut-noi", seconds: runSeconds)
        note("sau-khi-bam-nut-noi", tree: false)
    }
}
