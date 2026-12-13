// Thăm dò OCR của Vision trên ảnh mẫu: chạy nhiều cấu hình ngôn ngữ rồi in kết quả thô
// (chuỗi, độ tin cậy, khung từng dòng và từng từ) để thiết kế bước hợp nhất nhiều lượt đọc.
// Biên dịch được cho cả macOS lẫn iOS Simulator (chạy bằng `xcrun simctl spawn`).
import CoreGraphics
import Foundation
import ImageIO
import NaturalLanguage
import Vision

setvbuf(stdout, nil, _IOLBF, 0)

struct Pass {
    let name: String
    let languages: [String]
    let auto: Bool
    let correction: Bool
}

func loadImage(_ path: String) -> CGImage? {
    guard let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil) else { return nil }
    return CGImageSourceCreateImageAtIndex(src, 0, nil)
}

/// Khung chuẩn hoá của Vision (gốc dưới-trái) -> "x,y,rộng,cao" theo pixel (gốc trên-trái).
func px(_ bb: CGRect, _ w: Int, _ h: Int) -> String {
    let x = Int((bb.minX * CGFloat(w)).rounded())
    let y = Int(((1 - bb.maxY) * CGFloat(h)).rounded())
    let ww = Int((bb.width * CGFloat(w)).rounded())
    let hh = Int((bb.height * CGFloat(h)).rounded())
    return "\(x),\(y),\(ww),\(hh)"
}

func nlGuess(_ text: String) -> String {
    let recognizer = NLLanguageRecognizer()
    recognizer.processString(text)
    let hyp = recognizer.languageHypotheses(withMaximum: 3).sorted { $0.value > $1.value }
    return hyp.map { "\($0.key.rawValue):" + String(format: "%.2f", $0.value) }.joined(separator: ",")
}

func isCjk(_ ch: Character) -> Bool {
    guard let v = ch.unicodeScalars.first?.value else { return false }
    return (0x3040...0x30FF).contains(v) || (0x3400...0x4DBF).contains(v) || (0x4E00...0x9FFF).contains(v)
        || (0xAC00...0xD7AF).contains(v)
}

/// Khung của từng từ (tách theo khoảng trắng); từ có chữ CJK thì in thêm khung từng ký tự.
func tokenBoxes(_ cand: VNRecognizedText, _ w: Int, _ h: Int) -> String {
    let s = cand.string
    var parts: [String] = []
    var i = s.startIndex
    while i < s.endIndex {
        while i < s.endIndex, s[i].isWhitespace { i = s.index(after: i) }
        if i >= s.endIndex { break }
        var j = i
        while j < s.endIndex, !s[j].isWhitespace { j = s.index(after: j) }
        let word = String(s[i..<j])
        if let box = try? cand.boundingBox(for: i..<j) {
            parts.append("\(word)@\(px(box.boundingBox, w, h))")
        } else {
            parts.append("\(word)@nil")
        }
        if word.count > 1, word.contains(where: isCjk) {
            var k = i
            var chars: [String] = []
            while k < j {
                let n = s.index(after: k)
                if let box = try? cand.boundingBox(for: k..<n) {
                    chars.append("\(s[k])@\(px(box.boundingBox, w, h))")
                } else {
                    chars.append("\(s[k])@nil")
                }
                k = n
            }
            parts.append("{" + chars.joined(separator: " ") + "}")
        }
        i = j
    }
    return parts.joined(separator: " ")
}

func runPass(_ image: CGImage, _ pass: Pass, cpuOnly: Bool) -> Bool {
    let w = image.width
    let h = image.height
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.usesLanguageCorrection = pass.correction
    if !pass.languages.isEmpty { request.recognitionLanguages = pass.languages }
    request.automaticallyDetectsLanguage = pass.auto
    if cpuOnly { request.usesCPUOnly = true }
    let handler = VNImageRequestHandler(cgImage: image, options: [:])
    let t0 = Date()
    do {
        try handler.perform([request])
    } catch {
        print("## pass=\(pass.name) cpuOnly=\(cpuOnly) ERROR \(error)")
        return false
    }
    let dt = Date().timeIntervalSince(t0)
    let observations = (request.results ?? []).sorted { a, b in
        let ay = 1 - a.boundingBox.maxY
        let by = 1 - b.boundingBox.maxY
        if abs(ay - by) > 0.004 { return ay < by }
        return a.boundingBox.minX < b.boundingBox.minX
    }
    print("## pass=\(pass.name) langs=\(pass.languages) auto=\(pass.auto) corr=\(pass.correction) cpuOnly=\(cpuOnly) "
        + "rev=\(request.revision) n=\(observations.count) time=" + String(format: "%.2fs", dt))
    for (idx, o) in observations.enumerated() {
        let cands = o.topCandidates(3)
        guard let top = cands.first else { continue }
        var line = "[\(idx)] c=" + String(format: "%.2f", top.confidence) + " box=\(px(o.boundingBox, w, h)) "
            + "\"\(top.string)\" nl=\(nlGuess(top.string))"
        line += " | " + tokenBoxes(top, w, h)
        if cands.count > 1 {
            let alts = cands.dropFirst().map { "\"\($0.string)\"(" + String(format: "%.2f", $0.confidence) + ")" }
            line += " | alt: " + alts.joined(separator: " ")
        }
        print(line)
    }
    return true
}

let args = Array(CommandLine.arguments.dropFirst())
print("os=\(ProcessInfo.processInfo.operatingSystemVersionString)")
let info = VNRecognizeTextRequest()
info.recognitionLevel = .accurate
print("revision mặc định=\(info.revision) hỗ trợ=\(VNRecognizeTextRequest.supportedRevisions.map { $0 })")
let supported = (try? info.supportedRecognitionLanguages()) ?? []
print("ngôn ngữ accurate (\(supported.count)): \(supported)")
let fastInfo = VNRecognizeTextRequest()
fastInfo.recognitionLevel = .fast
print("ngôn ngữ fast: \((try? fastInfo.supportedRecognitionLanguages()) ?? [])")

let latin = ["vi-VT", "en-US", "fr-FR", "de-DE", "es-ES", "pt-BR", "it-IT"]
let everything = ["zh-Hant", "zh-Hans", "ja-JP", "ko-KR", "ru-RU", "uk-UA", "vi-VT", "en-US"]
let passes: [Pass] = [
    Pass(name: "auto", languages: [], auto: true, correction: true),
    Pass(name: "auto-nocorr", languages: [], auto: true, correction: false),
    Pass(name: "default", languages: [], auto: false, correction: true),
    Pass(name: "latin-vi", languages: latin, auto: false, correction: true),
    Pass(name: "latin-vi-nocorr", languages: latin, auto: false, correction: false),
    Pass(name: "vi-only", languages: ["vi-VT"], auto: false, correction: true),
    Pass(name: "en-only", languages: ["en-US"], auto: false, correction: true),
    Pass(name: "zh-hans-hant", languages: ["zh-Hans", "zh-Hant"], auto: false, correction: true),
    Pass(name: "zh-hant-hans", languages: ["zh-Hant", "zh-Hans"], auto: false, correction: true),
    Pass(name: "zh-nocorr", languages: ["zh-Hant", "zh-Hans"], auto: false, correction: false),
    Pass(name: "zh-vi-en", languages: ["zh-Hant", "zh-Hans", "vi-VT", "en-US"], auto: false, correction: true),
    Pass(name: "ja", languages: ["ja-JP"], auto: false, correction: true),
    Pass(name: "ko", languages: ["ko-KR"], auto: false, correction: true),
    Pass(name: "ru-uk", languages: ["ru-RU", "uk-UA"], auto: false, correction: true),
    Pass(name: "ru-nocorr", languages: ["ru-RU", "uk-UA"], auto: false, correction: false),
    Pass(name: "ru-vi-en", languages: ["ru-RU", "vi-VT", "en-US"], auto: false, correction: true),
    Pass(name: "mix-all", languages: everything, auto: false, correction: true),
    Pass(name: "auto-all", languages: everything, auto: true, correction: true),
    Pass(name: "auto-vi-first", languages: ["vi-VT", "en-US", "zh-Hant", "zh-Hans", "ru-RU", "ja-JP", "ko-KR"],
         auto: true, correction: true),
]

for path in args {
    guard let image = loadImage(path) else {
        print("# KHÔNG ĐỌC ĐƯỢC ẢNH \(path)")
        continue
    }
    print("# image=\(URL(fileURLWithPath: path).lastPathComponent) \(image.width)x\(image.height)")
    for pass in passes {
        let langs = pass.languages.filter { supported.contains($0) }
        if !pass.languages.isEmpty, langs.first != pass.languages.first {
            print("## pass=\(pass.name) BỎ QUA: ngôn ngữ đầu \(pass.languages.first ?? "") không được hỗ trợ")
            continue
        }
        let effective = Pass(name: pass.name, languages: langs, auto: pass.auto, correction: pass.correction)
        if !runPass(image, effective, cpuOnly: false) {
            _ = runPass(image, effective, cpuOnly: true)
        }
    }
}
print("# xong")
