import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Lỗi khi gọi dịch vụ dịch.
struct TranslateError: Error, Equatable, LocalizedError {
    let message: String
    /// Google từ chối hoặc tạm giới hạn (429, bị chuyển sang trang chặn, phản hồi không hợp lệ).
    var rateLimited = false
    /// Mã HTTP (nếu có).
    var status: Int?

    var errorDescription: String? { message }
}

/// Bộ dịch nhiều đoạn, mỗi đoạn với ngôn ngữ nguồn riêng. Phần tử nil trong kết quả = đoạn đó dịch lỗi.
protocol Translator {
    func translateGrouped(_ texts: [String], sources: [String], target: String) async throws -> [String?]
}

/// Dịch văn bản qua Google Translate (endpoint translate.googleapis.com, client gtx).
final class GoogleTranslator: Translator {
    /// Độ dài tối đa (sau khi mã hoá URL) của tham số q trong một yêu cầu GET.
    /// Không dùng POST: Google hay chuyển POST sang trang chặn "sorry" (nghi lưu lượng tự động).
    static let maxQ = 1800

    private static let base = "https://translate.googleapis.com/translate_a/single"
    private static let userAgent =
        "Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) "
        + "Version/17.5 Mobile/15E148 Safari/604.1"
    private static let maxConcurrent = 3

    static let shared = GoogleTranslator()

    private let session: URLSession
    private let retryDelay: TimeInterval

    /// - Parameters:
    ///   - configuration: cấu hình URLSession (kiểm thử truyền cấu hình có URLProtocol giả).
    ///   - retryDelay: thời gian chờ cơ sở giữa các lần thử lại (giây).
    init(configuration: URLSessionConfiguration? = nil, retryDelay: TimeInterval = 0.7) {
        let cfg: URLSessionConfiguration
        if let configuration = configuration {
            cfg = configuration
        } else {
            cfg = URLSessionConfiguration.ephemeral
            cfg.timeoutIntervalForRequest = 15
            cfg.timeoutIntervalForResource = 40
            cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
            cfg.httpShouldSetCookies = false
        }
        session = URLSession(configuration: cfg, delegate: NoRedirectDelegate(), delegateQueue: nil)
        self.retryDelay = retryDelay
    }

    deinit {
        session.finishTasksAndInvalidate()
    }

    /// Dịch một đoạn văn bản (tự chia nhỏ theo câu nếu quá dài).
    func translate(_ text: String, source: String, target: String) async throws -> String {
        if text.isBlank { return text }
        let parts = Self.splitForRequest(text, Self.maxQ)
        let sep = ["zh", "ja"].contains(LangRouting.base(target)) ? "" : " "
        var out: [String] = []
        out.reserveCapacity(parts.count)
        for p in parts {
            out.append(try await requestWithRetry(p, source, target).trimmed)
        }
        return out.joined(separator: sep)
    }

    /// Dịch nhiều đoạn, mỗi đoạn với ngôn ngữ nguồn riêng (`sources`). Các đoạn cùng ngôn ngữ được
    /// gộp thành ít yêu cầu (mỗi đoạn một dòng). Kết quả nil = đoạn đó dịch lỗi; một lô lỗi không
    /// làm hỏng các lô khác. Chỉ ném lỗi khi không dịch được đoạn nào.
    func translateGrouped(_ texts: [String], sources: [String], target: String) async throws -> [String?] {
        precondition(texts.count == sources.count)
        let clean = texts.map { $0.replacingOccurrences(of: "\n", with: " ").trimmed }
        var order: [String] = []
        var groups: [String: [Int]] = [:]
        for i in clean.indices {
            if groups[sources[i]] == nil { order.append(sources[i]) }
            groups[sources[i], default: []].append(i)
        }
        var jobs: [(sl: String, idx: [Int])] = []
        for sl in order {
            for batch in Self.packBatches(groups[sl] ?? [], clean, Self.maxQ) {
                jobs.append((sl, batch))
            }
        }

        let results: [JobResult] = await withTaskGroup(of: JobResult.self) { group in
            var collected: [JobResult] = []
            var next = 0
            var running = 0
            while next < jobs.count || running > 0 {
                while running < Self.maxConcurrent && next < jobs.count {
                    let job = jobs[next]
                    next += 1
                    running += 1
                    group.addTask { await self.run(job.sl, job.idx, clean, target) }
                }
                if let r = await group.next() {
                    running -= 1
                    collected.append(r)
                } else {
                    break
                }
            }
            return collected
        }
        try Task.checkCancellation()

        var out = [String?](repeating: nil, count: texts.count)
        var lastError: Error?
        for r in results {
            for (i, t) in r.values { out[i] = t }
            if let e = r.error { lastError = e }
        }
        if !texts.isEmpty && out.allSatisfy({ $0 == nil }) {
            throw lastError ?? TranslateError(message: "Translate failed")
        }
        return out
    }

    private struct JobResult {
        var values: [(Int, String)] = []
        var error: Error?
    }

    private func run(_ sl: String, _ idx: [Int], _ clean: [String], _ target: String) async -> JobResult {
        var r = JobResult()
        do {
            if idx.count == 1 {
                r.values.append((idx[0], try await translate(clean[idx[0]], source: sl, target: target)))
            } else {
                let q = idx.map { clean[$0] }.joined(separator: "\n")
                let res = try await requestWithRetry(q, sl, target)
                let lines = res.split(separator: "\n", omittingEmptySubsequences: false)
                    .map { String($0).trimmed }
                    .filter { !$0.isEmpty }
                if lines.count == idx.count {
                    for (k, i) in idx.enumerated() { r.values.append((i, lines[k])) }
                } else {
                    // Không tách được kết quả theo dòng: dịch riêng từng đoạn
                    for i in idx {
                        r.values.append((i, try await translate(clean[i], source: sl, target: target)))
                    }
                }
            }
        } catch {
            r.error = error
        }
        return r
    }

    // MARK: - Chia lô / chia đoạn

    /// Gom các đoạn (theo thứ tự) thành lô sao cho q mã hoá không vượt quá `maxEncoded`.
    static func packBatches(_ indices: [Int], _ texts: [String], _ maxEncoded: Int) -> [[Int]] {
        var batches: [[Int]] = []
        var cur: [Int] = []
        var len = 0
        for i in indices {
            let l = encodedLength(texts[i]) + 3 // "%0A"
            if !cur.isEmpty && len + l > maxEncoded {
                batches.append(cur)
                cur = []
                len = 0
            }
            cur.append(i)
            len += l
        }
        if !cur.isEmpty { batches.append(cur) }
        return batches
    }

    private static let sentenceEnd: Set<Character> = Set(".!?…。！？")
    private static let asciiSpace: Set<Character> = [" ", "\t", "\n", "\u{0B}", "\u{0C}", "\r", "\r\n"]

    /// Chia văn bản dài thành các phần (ưu tiên ranh giới câu) có q mã hoá ≤ `maxEncoded`.
    static func splitForRequest(_ text: String, _ maxEncoded: Int) -> [String] {
        if encodedLength(text) <= maxEncoded { return [text] }
        // Tách ngay sau dấu kết câu, bỏ khoảng trắng theo sau
        var sentences: [String] = []
        var cur = ""
        let chars = Array(text)
        var i = 0
        while i < chars.count {
            let c = chars[i]
            cur.append(c)
            i += 1
            if sentenceEnd.contains(c) {
                sentences.append(cur)
                cur = ""
                while i < chars.count && asciiSpace.contains(chars[i]) { i += 1 }
            }
        }
        sentences.append(cur)
        var pieces: [String] = []
        for s in sentences where !s.isBlank {
            if encodedLength(s) <= maxEncoded {
                pieces.append(s)
            } else {
                pieces.append(contentsOf: hardSplit(s, maxEncoded))
            }
        }
        var out: [String] = []
        var sb = ""
        for p in pieces {
            let candidate = sb.isEmpty ? p : sb + " " + p
            if !sb.isEmpty && encodedLength(candidate) > maxEncoded {
                out.append(sb)
                sb = p
            } else {
                sb = candidate
            }
        }
        if !sb.isEmpty { out.append(sb) }
        return out
    }

    /// Cắt câu quá dài tại khoảng trắng (hoặc theo ký tự nếu không có khoảng trắng).
    private static func hardSplit(_ s: String, _ maxEncoded: Int) -> [String] {
        var out: [String] = []
        var rest = Array(s.trimmed)
        while !rest.isEmpty && encodedLength(String(rest)) > maxEncoded {
            var cut = rest.count
            while cut > 1 && encodedLength(String(rest[0..<cut])) > maxEncoded { cut = cut * 3 / 4 }
            // khoảng trắng cuối cùng ở vị trí ≤ cut
            var space = -1
            var k = min(cut, rest.count - 1)
            while k >= 0 {
                if rest[k] == " " {
                    space = k
                    break
                }
                k -= 1
            }
            if space > cut / 2 { cut = space }
            out.append(String(rest[0..<cut]).trimmed)
            rest = Array(String(rest[cut...]).trimmed)
        }
        if !rest.isEmpty { out.append(String(rest)) }
        return out
    }

    // MARK: - Mã hoá / phân tích

    private static let hex = Array("0123456789ABCDEF".utf8)

    private static func isUnreserved(_ b: UInt8) -> Bool {
        switch b {
        case 0x61...0x7A, 0x41...0x5A, 0x30...0x39: return true // a-z A-Z 0-9
        case 0x2E, 0x2D, 0x2A, 0x5F: return true // . - * _
        default: return false
        }
    }

    /// Mã hoá kiểu application/x-www-form-urlencoded (UTF-8): chữ/số và `.-*_` giữ nguyên,
    /// dấu cách thành `+`, còn lại thành `%XX`.
    static func enc(_ s: String) -> String {
        var bytes: [UInt8] = []
        bytes.reserveCapacity(s.utf8.count * 3)
        for b in s.utf8 {
            if isUnreserved(b) {
                bytes.append(b)
            } else if b == 0x20 {
                bytes.append(0x2B)
            } else {
                bytes.append(0x25)
                bytes.append(hex[Int(b >> 4)])
                bytes.append(hex[Int(b & 0x0F)])
            }
        }
        return String(decoding: bytes, as: UTF8.self)
    }

    /// Độ dài của `enc(s)` mà không cần dựng chuỗi.
    static func encodedLength(_ s: String) -> Int {
        var n = 0
        for b in s.utf8 { n += (isUnreserved(b) || b == 0x20) ? 1 : 3 }
        return n
    }

    /// Lấy bản dịch từ phản hồi JSON của endpoint gtx: `[[["bản dịch","gốc",...],...],...]`.
    static func parse(_ body: Data) throws -> String {
        let json = try JSONSerialization.jsonObject(with: body, options: [])
        guard let root = json as? [Any] else {
            throw TranslateError(message: "Google Translate: phản hồi không hợp lệ", rateLimited: true)
        }
        guard let parts = root.first as? [Any] else { return "" }
        var sb = ""
        for seg in parts {
            if let arr = seg as? [Any], let s = arr.first as? String { sb += s }
        }
        return sb
    }

    static func parse(_ body: String) throws -> String {
        try parse(Data(body.utf8))
    }

    // MARK: - Gọi mạng

    private func requestWithRetry(_ q: String, _ source: String, _ target: String) async throws -> String {
        var attempt = 0
        while true {
            do {
                return try await request(q, source, target)
            } catch let e as TranslateError {
                // 429/5xx: thử lại sau một chút. Trang chặn (302 -> sorry) thì không thử lại.
                let status = e.status ?? 0
                let retryable = status == 429 || (500...599).contains(status)
                if attempt >= 2 || !retryable { throw e }
            }
            attempt += 1
            try await Task.sleep(nanoseconds: UInt64(max(0, retryDelay) * Double(attempt) * 1_000_000_000))
        }
    }

    private func request(_ q: String, _ source: String, _ target: String) async throws -> String {
        let string = "\(Self.base)?client=gtx&sl=\(Self.enc(source))&tl=\(Self.enc(target))"
            + "&dt=t&ie=UTF-8&oe=UTF-8&q=\(Self.enc(q))"
        guard let url = URL(string: string) else {
            throw TranslateError(message: "Google Translate: địa chỉ không hợp lệ")
        }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        let (data, response) = try await fetch(req)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        if code == 429 || (300...399).contains(code) {
            throw TranslateError(message: "Google Translate HTTP \(code)", rateLimited: true, status: code)
        }
        if code != 200 {
            throw TranslateError(message: "Google Translate HTTP \(code)", status: code)
        }
        do {
            return try Self.parse(data)
        } catch {
            throw TranslateError(message: "Google Translate: phản hồi không hợp lệ", rateLimited: true)
        }
    }

    private func fetch(_ req: URLRequest) async throws -> (Data, URLResponse) {
        let box = TaskBox()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<(Data, URLResponse), Error>) in
                let task = session.dataTask(with: req) { data, response, error in
                    if let error = error {
                        cont.resume(throwing: error)
                    } else if let response = response {
                        cont.resume(returning: (data ?? Data(), response))
                    } else {
                        cont.resume(throwing: URLError(.badServerResponse))
                    }
                }
                box.set(task)
                task.resume()
            }
        } onCancel: {
            box.cancel()
        }
    }
}

/// Không đi theo chuyển hướng: Google chuyển yêu cầu bị nghi là tự động sang trang "sorry".
private final class NoRedirectDelegate: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

/// Giữ tác vụ mạng đang chạy để huỷ được khi Task bị huỷ.
private final class TaskBox: @unchecked Sendable {
    private let lock = NSLock()
    private var task: URLSessionTask?
    private var cancelled = false

    func set(_ t: URLSessionTask) {
        lock.lock()
        task = t
        let c = cancelled
        lock.unlock()
        if c { t.cancel() }
    }

    func cancel() {
        lock.lock()
        cancelled = true
        let t = task
        lock.unlock()
        t?.cancel()
    }
}
