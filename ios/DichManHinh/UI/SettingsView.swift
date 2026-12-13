import SwiftUI
import UIKit

/// Cài đặt kiểu hiển thị của chữ dịch (nền, màu, cỡ, font), có ô xem trước.
struct SettingsView: View {
    @EnvironmentObject private var model: AppModel

    private var opacity: Binding<Double> {
        Binding(
            get: { Double(model.style.bgOpacity) },
            set: { model.style.bgOpacity = Int($0.rounded()) })
    }

    var body: some View {
        Form {
            Section(L10n.setPreview) {
                StylePreview(style: model.style)
                    .listRowInsets(EdgeInsets())
            }

            Section(L10n.setBackground) {
                Toggle(L10n.setTransparent, isOn: $model.style.transparentBg)
                    .accessibilityIdentifier("settings.transparent")
                if !model.style.transparentBg {
                    Toggle(L10n.setAutoBg, isOn: $model.style.autoBg)
                    if !model.style.autoBg {
                        ColorRow(title: L10n.setBgColor, selection: $model.style.bgColor)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(L10n.setBgOpacity(model.style.bgOpacity))
                        Slider(value: opacity, in: 0...100, step: 5)
                            .accessibilityLabel(L10n.setBgOpacity(model.style.bgOpacity))
                    }
                }
                Toggle(L10n.setBorder, isOn: $model.style.border)
            }

            Section(L10n.setText) {
                Toggle(L10n.setAutoTextColor, isOn: $model.style.autoTextColor)
                if !model.style.autoTextColor {
                    ColorRow(title: L10n.setTextColor, selection: $model.style.textColor)
                }
                Toggle(L10n.setAutoSize, isOn: $model.style.autoSize)
                if !model.style.autoSize {
                    Stepper(
                        L10n.setTextSize(model.style.textSize), value: $model.style.textSize,
                        in: OverlayStyle.minSize...OverlayStyle.maxSize)
                }
                Picker(L10n.setFont, selection: $model.style.font) {
                    ForEach(OverlayStyle.FontKind.allCases) { kind in
                        Text(kind.label).tag(kind)
                    }
                }
                Toggle(L10n.setBold, isOn: $model.style.bold)
                Toggle(L10n.setOutline, isOn: $model.style.outline)
            }

            Section {
                Button(L10n.setReset, role: .destructive) {
                    model.style = .default
                }
                .accessibilityIdentifier("settings.reset")
            }
        }
        .navigationTitle(L10n.settingsTitle)
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Hàng chọn màu từ bảng màu có sẵn.
struct ColorRow: View {
    let title: String
    @Binding var selection: RGB

    private let columns = [GridItem(.adaptive(minimum: 36, maximum: 44), spacing: 10)]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
            LazyVGrid(columns: columns, alignment: .leading, spacing: 10) {
                ForEach(OverlayStyle.colors, id: \.self) { color in
                    Button {
                        selection = color
                    } label: {
                        ZStack {
                            Circle()
                                .fill(Color(uiColor: color.uiColor))
                            Circle()
                                .strokeBorder(Color.secondary.opacity(0.5), lineWidth: 1)
                            if color == selection {
                                Image(systemName: "checkmark")
                                    .font(.footnote.weight(.bold))
                                    .foregroundColor(color.luminance > 0.55 ? .black : .white)
                            }
                        }
                        .frame(width: 34, height: 34)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L10n.colorDesc(color.hex))
                    .accessibilityAddTraits(color == selection ? .isSelected : [])
                }
            }
        }
        .padding(.vertical, 4)
    }
}

/// Ô xem trước: một ảnh mẫu được vẽ bản dịch bằng đúng bộ vẽ của màn hình kết quả.
struct StylePreview: View {
    let style: OverlayStyle

    var body: some View {
        if let sample = PreviewSample.shared {
            Image(uiImage: sample.render(style))
                .resizable()
                .scaledToFit()
                .accessibilityLabel(L10n.setPreview)
                .accessibilityIdentifier("settings.preview")
        }
    }
}

/// Ảnh mẫu cho ô xem trước: nửa trên nền sáng, nửa dưới nền tối, mỗi nửa một đoạn chữ "gốc".
struct PreviewSample {
    let image: CGImage
    let pixels: PixelBuffer?
    let blocks: [TranslatedBlock]

    static let shared: PreviewSample? = make()

    func render(_ style: OverlayStyle) -> UIImage {
        OverlayRenderer.render(image: image, blocks: blocks, style: style, pixels: pixels).image
    }

    private static let drawOptions: NSStringDrawingOptions = [.usesLineFragmentOrigin, .usesFontLeading]

    private static func make() -> PreviewSample? {
        let size = CGSize(width: 780, height: 330)
        let split: CGFloat = 140
        let items: [(original: String, translated: String, font: UIFont, color: UIColor, origin: CGPoint, width: CGFloat)] = [
            (L10n.previewOriginal1, L10n.previewTranslated1, UIFont.systemFont(ofSize: 40, weight: .semibold),
             UIColor(white: 0.12, alpha: 1), CGPoint(x: 36, y: 44), 708),
            (L10n.previewOriginal2, L10n.previewTranslated2, UIFont.systemFont(ofSize: 34, weight: .regular),
             UIColor(white: 0.96, alpha: 1), CGPoint(x: 36, y: split + 44), 708),
        ]
        var blocks: [TranslatedBlock] = []
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard
        let drawn = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            UIColor(red: 0.96, green: 0.94, blue: 0.90, alpha: 1).setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: size.width, height: split))
            UIColor(red: 0.10, green: 0.21, blue: 0.36, alpha: 1).setFill()
            ctx.fill(CGRect(x: 0, y: split, width: size.width, height: size.height - split))
            for (index, item) in items.enumerated() {
                let text = NSAttributedString(
                    string: item.original, attributes: [.font: item.font, .foregroundColor: item.color])
                let box = text.boundingRect(
                    with: CGSize(width: item.width, height: .greatestFiniteMagnitude), options: drawOptions, context: nil)
                let rect = CGRect(
                    x: item.origin.x, y: item.origin.y, width: box.width.rounded(.up), height: box.height.rounded(.up))
                text.draw(with: rect, options: drawOptions, context: nil)
                let lines = max(1, Int((rect.height / item.font.lineHeight).rounded()))
                blocks.append(TranslatedBlock(
                    id: index, original: item.original, translated: item.translated, rect: rect, lines: lines))
            }
        }
        guard let cg = drawn.cgImage else { return nil }
        return PreviewSample(image: cg, pixels: ImageUtils.pixels(of: cg), blocks: blocks)
    }
}
