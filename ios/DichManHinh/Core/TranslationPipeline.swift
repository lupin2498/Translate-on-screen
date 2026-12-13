import Foundation

/// Một khối chữ đọc được trên ảnh (đã ghép thành đoạn/ô bảng), toạ độ pixel của ảnh.
struct OcrBlock: Equatable {
    var text: String
    var rect: CGRect
    var lines: Int = 1
}

/// Một khối đã dịch, sẽ được vẽ đè lên vị trí chữ gốc.
struct TranslatedBlock: Equatable, Identifiable {
    let id: Int
    var original: String
    var translated: String
    var rect: CGRect
    var lines: Int
}

/// Nhận diện ngôn ngữ của một đoạn chữ: mã BCP-47, "und" nếu không chắc.
protocol LanguageDetecting {
    func detect(_ text: String) -> String
}

/// Thông tin từng đoạn đã xử lý (ghi log, kiểm thử).
struct TranslationUnit: Equatable {
    var original: String
    var rect: CGRect
    var lines: Int
    var lang: String
    var action: LangRouting.Action
    var translated: String?
}

/// Kết quả dịch một ảnh.
struct TranslationOutcome {
    enum Status: Equatable {
        /// Có ít nhất một khối để hiện.
        case ok
        /// Không đọc được chữ nào trên ảnh.
        case noText
        /// Có chữ nhưng đều đã ở ngôn ngữ đích hoặc không cần dịch.
        case nothingToTranslate
        /// Không dịch được đoạn nào (lỗi mạng, Google từ chối...).
        case failed
    }

    var status: Status
    /// Các khối sẽ vẽ (bản dịch khác bản gốc).
    var blocks: [TranslatedBlock] = []
    /// Mọi đoạn đọc được.
    var units: [TranslationUnit] = []
    /// Thông báo cho người dùng: lỗi, hoặc cảnh báo khi chỉ dịch được một phần.
    var message: String?
    /// Số đoạn đã gửi đi dịch và số đoạn dịch lỗi.
    var todoCount = 0
    var failedCount = 0
}

/// Trình tự dịch một ảnh sau bước OCR (bám theo `translateScreen` của bản Android):
/// làm sạch -> nhận diện ngôn ngữ TỪNG đoạn -> quyết định dịch/bỏ qua -> dịch theo nhóm ngôn ngữ
/// -> chỉ hiện đoạn có bản dịch khác bản gốc -> thông báo lỗi.
enum TranslationPipeline {
    /// Bỏ ký tự rác do OCR đọc nhầm hình ảnh, khoảng trắng giữa chữ Hán ("不 是"); bỏ khối không đáng dịch.
    static func prepare(_ blocks: [OcrBlock]) -> [OcrBlock] {
        blocks
            .map { OcrBlock(text: TextPrep.clean($0.text), rect: $0.rect, lines: $0.lines) }
            .filter { ParagraphBuilder.isTranslatable($0.text) }
    }

    /// - Parameters:
    ///   - ocr: các khối từ bước OCR (chưa làm sạch).
    ///   - unreadable: bước OCR đã phải bỏ chữ rác (để báo "không đọc được rõ" thay vì "không có chữ").
    static func run(
        ocr: [OcrBlock], unreadable: Bool = false, source: String, target: String,
        detector: LanguageDetecting, translator: Translator
    ) async throws -> TranslationOutcome {
        let blocks = prepare(ocr)
        if blocks.isEmpty {
            return TranslationOutcome(status: .noText, message: unreadable ? L10n.unreadableText : L10n.noText)
        }

        // Nhận diện ngôn ngữ TỪNG đoạn rồi mới quyết định dịch hay bỏ qua: nếu để Google tự nhận
        // diện cả lô, màn hình trộn tiếng Việt + tiếng Trung sẽ bị coi là tiếng Việt.
        // Chữ IN HOA toàn bộ (tiêu đề video) được dịch ở dạng chữ thường rồi in hoa lại bản dịch.
        let caps = blocks.map { TextPrep.isAllCaps($0.text) }
        let query = blocks.indices.map { caps[$0] ? TextPrep.toSentenceCase(blocks[$0].text) : blocks[$0].text }
        let langs = query.map { detector.detect($0) }
        let routed = langs.map { LangRouting.decide(detected: $0, source: source, target: target) }
        // Nhãn giao diện là tên riêng ("Shorts", "Reels" trong ứng dụng đã Việt hoá): giữ nguyên
        let labels = UiLabels.keep(blocks.indices.map { i in
            UiLabels.Item(text: blocks[i].text, rect: blocks[i].rect, lines: blocks[i].lines,
                          isTarget: routed[i] == .skipTarget)
        })
        let actions: [LangRouting.Action] = routed.indices.map { i in
            if labels.contains(i), case .translate = routed[i] { return .skipLabel }
            return routed[i]
        }
        var todo: [Int] = []
        var sources: [String] = []
        for i in blocks.indices {
            if case .translate(let sl) = actions[i] {
                todo.append(i)
                sources.append(sl)
            }
        }

        var results = [String?](repeating: nil, count: blocks.count)
        var error: Error?
        if !todo.isEmpty {
            do {
                let r = try await translator.translateGrouped(todo.map { query[$0] }, sources: sources, target: target)
                for (k, i) in todo.enumerated() where k < r.count {
                    if let t = r[k] { results[i] = caps[i] ? t.uppercased() : t }
                }
            } catch is CancellationError {
                throw CancellationError()
            } catch let e {
                if Task.isCancelled { throw CancellationError() }
                error = e
            }
        }

        let units = blocks.indices.map { i in
            TranslationUnit(original: blocks[i].text, rect: blocks[i].rect, lines: blocks[i].lines,
                            lang: langs[i], action: actions[i], translated: results[i])
        }
        // Đoạn có bản dịch khác bản gốc mới được vẽ; đoạn giống hệt (số, tên riêng...) để nguyên.
        var shown: [TranslatedBlock] = []
        for i in blocks.indices {
            guard let t = results[i], !sameText(blocks[i].text, t) else { continue }
            shown.append(TranslatedBlock(id: i, original: blocks[i].text, translated: t,
                                         rect: blocks[i].rect, lines: blocks[i].lines))
        }
        let failed = todo.filter { results[$0] == nil }.count
        var outcome = TranslationOutcome(status: .ok, blocks: shown, units: units,
                                         todoCount: todo.count, failedCount: failed)
        if shown.isEmpty {
            let allFailed = !todo.isEmpty && failed == todo.count
            if allFailed {
                outcome.status = .failed
                outcome.message = errorMessage(error)
            } else {
                outcome.status = .nothingToTranslate
                outcome.message = L10n.nothingToTranslate(blocks.count, Languages.name(of: target))
            }
        } else if failed > 0 {
            outcome.message = L10n.partialFailed(failed, todo.count)
        }
        return outcome
    }

    /// Hai chuỗi "giống nhau" nếu chỉ khác hoa/thường, dấu câu, khoảng trắng.
    static func sameText(_ a: String, _ b: String) -> Bool {
        func norm(_ s: String) -> String { String(s.lowercased().filter { $0.isAlnum }) }
        return norm(a) == norm(b)
    }

    /// Thông báo lỗi dịch cho người dùng.
    static func errorMessage(_ error: Error?) -> String {
        if let e = error as? TranslateError {
            return e.rateLimited ? L10n.rateLimited : L10n.networkError
        }
        if let e = error {
            let ns = e as NSError
            if ns.domain == NSURLErrorDomain { return L10n.networkError }
            return L10n.genericError(e.localizedDescription)
        }
        return L10n.genericError(nil)
    }
}
