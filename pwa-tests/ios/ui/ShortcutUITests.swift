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
        if tree { try? app.debugDescription.write(toFile: "\(out)/\(tag).txt", atomically: true, encoding: .utf8) }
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

    private func addAction(_ name: String, search: String) {
        if !tap(["Tìm kiếm tác vụ", "Tìm kiếm ứng dụng và tác vụ"], contains: true, timeout: 8, last: true) { note("khong-thay-o-tim") }
        sleep(1)
        let field = app.searchFields.allElementsBoundByIndex.last(where: { $0.isHittable }) ?? app.textFields.allElementsBoundByIndex.last(where: { $0.isHittable })
        if let f = field { f.tap(); f.typeText(search) } else { app.typeText(search) }
        sleep(2)
        note("tim-\(step)")
        if !tap([name], timeout: 5, last: true) { tap([name], contains: true, timeout: 3, last: true) }
        sleep(2)
        note("da-them-\(step)")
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
            let p = NSPredicate(format: "label BEGINSWITH[c] %@ AND elementType != %d AND elementType != %d", name,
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

    func testTaoPhimTat() throws {
        try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        app.launch()
        sleep(4)
        tap(["Tiếp tục"], timeout: 3)
        note("mo-ung-dung")
        if !tap(["Tạo phím tắt", "Phím tắt mới", "Thêm"], timeout: 4) {
            if #available(iOS 16.4, *) { XCUIDevice.shared.system.open(URL(string: "shortcuts://create-shortcut")!) }
        }
        sleep(3)
        note("trinh-sua-trong")
        addAction("Chụp ảnh màn hình", search: "Chụp ảnh màn hình")
        addAction("Định cỡ lại hình ảnh", search: "Định cỡ lại")
        addAction("Chuyển đổi hình ảnh", search: "Chuyển đổi hình ảnh")
        addAction("Mã hóa Base64", search: "Base64")
        addAction("Văn bản", search: "Văn bản")
        addAction("Mở URL", search: "Mở URL")
        note("du-tac-vu")
        log("xong phần thêm tác vụ")
    }
}
