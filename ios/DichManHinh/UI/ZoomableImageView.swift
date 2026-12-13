import SwiftUI
import UIKit

/// Ảnh phóng to/kéo được; chạm một lần trả về toạ độ pixel trên ảnh.
struct ZoomableImageView: UIViewRepresentable {
    let image: UIImage
    var onTap: ((CGPoint) -> Void)?

    func makeUIView(context: Context) -> ZoomScrollView {
        let view = ZoomScrollView()
        view.onTap = onTap
        view.setImage(image)
        return view
    }

    func updateUIView(_ view: ZoomScrollView, context: Context) {
        view.onTap = onTap
        view.setImage(image)
    }
}

final class ZoomScrollView: UIScrollView, UIScrollViewDelegate {
    private let imageView = UIImageView()
    private var laidOutSize = CGSize.zero
    var onTap: ((CGPoint) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        delegate = self
        showsVerticalScrollIndicator = false
        showsHorizontalScrollIndicator = false
        bouncesZoom = true
        minimumZoomScale = 1
        maximumZoomScale = 8
        contentInsetAdjustmentBehavior = .never
        backgroundColor = .clear
        imageView.contentMode = .scaleAspectFit
        addSubview(imageView)

        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(handleDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        addGestureRecognizer(doubleTap)
        let singleTap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        singleTap.require(toFail: doubleTap)
        addGestureRecognizer(singleTap)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) không dùng")
    }

    func setImage(_ image: UIImage) {
        if imageView.image === image { return }
        let sameSize = imageView.image?.size == image.size
        imageView.image = image
        if !sameSize {
            laidOutSize = .zero
            setNeedsLayout()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, bounds.height > 0, bounds.size != laidOutSize else { return }
        laidOutSize = bounds.size
        zoomScale = 1
        imageView.frame = CGRect(origin: .zero, size: bounds.size)
        contentSize = bounds.size
        contentOffset = .zero
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }

    /// Vùng ảnh thật sự hiện trong `imageView` (ảnh được co vừa khung, giữ tỉ lệ).
    private func fittedImageRect() -> (rect: CGRect, scale: CGFloat)? {
        guard let image = imageView.image, image.size.width > 0, image.size.height > 0 else { return nil }
        let size = imageView.bounds.size
        let scale = min(size.width / image.size.width, size.height / image.size.height)
        guard scale > 0 else { return nil }
        let shown = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let origin = CGPoint(x: (size.width - shown.width) / 2, y: (size.height - shown.height) / 2)
        return (CGRect(origin: origin, size: shown), scale)
    }

    @objc private func handleTap(_ gesture: UITapGestureRecognizer) {
        guard let fitted = fittedImageRect() else { return }
        let p = gesture.location(in: imageView)
        guard fitted.rect.contains(p) else { return }
        onTap?(CGPoint(x: (p.x - fitted.rect.minX) / fitted.scale, y: (p.y - fitted.rect.minY) / fitted.scale))
    }

    @objc private func handleDoubleTap(_ gesture: UITapGestureRecognizer) {
        if zoomScale > minimumZoomScale + 0.01 {
            setZoomScale(minimumZoomScale, animated: true)
            return
        }
        let target = min(maximumZoomScale, 2.5)
        let p = gesture.location(in: imageView)
        let size = CGSize(width: bounds.width / target, height: bounds.height / target)
        zoom(to: CGRect(x: p.x - size.width / 2, y: p.y - size.height / 2, width: size.width, height: size.height), animated: true)
    }
}
