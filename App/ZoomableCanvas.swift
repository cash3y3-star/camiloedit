import ShelbyCore
import SwiftUI
import UIKit

/// Lienzo con zoom (pellizcar y doble toque). 1 punto del contenido = 1 píxel de la imagen,
/// así los toques llegan directamente en coordenadas de píxel.
struct ZoomableCanvas: UIViewRepresentable {
    let image: CGImage
    let boxes: [DetectedText]
    let selectedID: UUID?
    let onTap: (CGPoint) -> Void

    func makeUIView(context: Context) -> CanvasScrollView {
        CanvasScrollView()
    }

    func updateUIView(_ view: CanvasScrollView, context: Context) {
        view.onTap = onTap
        view.setImage(image)
        view.setBoxes(boxes, selected: selectedID)
    }
}

final class CanvasScrollView: UIScrollView, UIScrollViewDelegate {
    var onTap: ((CGPoint) -> Void)?

    private let content = UIView()
    private let imageView = UIImageView()
    private let boxLayer = CAShapeLayer()
    private let selectedLayer = CAShapeLayer()
    private var currentImage: CGImage?
    private var imageSize: CGSize = .zero
    private var needsFit = true

    override init(frame: CGRect) {
        super.init(frame: frame)
        delegate = self
        backgroundColor = .clear
        showsHorizontalScrollIndicator = false
        showsVerticalScrollIndicator = false
        bouncesZoom = true
        decelerationRate = .fast
        contentInsetAdjustmentBehavior = .never

        addSubview(content)
        imageView.layer.magnificationFilter = .nearest   // ver píxeles reales al acercar
        content.addSubview(imageView)

        boxLayer.fillColor = UIColor.systemYellow.withAlphaComponent(0.10).cgColor
        boxLayer.strokeColor = UIColor.systemYellow.withAlphaComponent(0.9).cgColor
        selectedLayer.fillColor = UIColor.systemBlue.withAlphaComponent(0.08).cgColor
        selectedLayer.strokeColor = UIColor.systemBlue.cgColor
        content.layer.addSublayer(boxLayer)
        content.layer.addSublayer(selectedLayer)

        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(doubleTapped(_:)))
        doubleTap.numberOfTapsRequired = 2
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
        tap.require(toFail: doubleTap)
        content.addGestureRecognizer(doubleTap)
        content.addGestureRecognizer(tap)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) no se usa") }

    func setImage(_ img: CGImage) {
        guard img !== currentImage else { return }
        currentImage = img
        imageView.image = UIImage(cgImage: img, scale: 1, orientation: .up)
        let size = CGSize(width: img.width, height: img.height)
        guard size != imageSize else { return }
        imageSize = size
        minimumZoomScale = 0.001
        zoomScale = 1
        content.transform = .identity
        content.frame = CGRect(origin: .zero, size: size)
        imageView.frame = content.bounds
        boxLayer.frame = content.bounds
        selectedLayer.frame = content.bounds
        contentSize = size
        needsFit = true
        setNeedsLayout()
    }

    func setBoxes(_ boxes: [DetectedText], selected: UUID?) {
        let normal = UIBezierPath()
        let sel = UIBezierPath()
        for b in boxes {
            if b.id == selected {
                sel.append(UIBezierPath(rect: b.rect.insetBy(dx: -2, dy: -2)))
            } else if selected == nil {
                normal.append(UIBezierPath(rect: b.rect))
            }
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        boxLayer.path = normal.cgPath
        selectedLayer.path = sel.cgPath
        updateLineWidths()
        CATransaction.commit()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard imageSize.width > 0, bounds.width > 0, bounds.height > 0 else { return }
        let fit = min(bounds.width / imageSize.width, bounds.height / imageSize.height)
        minimumZoomScale = fit
        maximumZoomScale = max(fit * 20, 6)
        if needsFit || zoomScale < fit {
            needsFit = false
            zoomScale = fit
        }
        centerContent()
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { content }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        centerContent()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        updateLineWidths()
        CATransaction.commit()
    }

    private func centerContent() {
        let w = content.frame.width, h = content.frame.height
        let ix = max(0, (bounds.width - w) / 2)
        let iy = max(0, (bounds.height - h) / 2)
        contentInset = UIEdgeInsets(top: iy, left: ix, bottom: iy, right: ix)
    }

    private func updateLineWidths() {
        let z = max(zoomScale, 0.001)
        boxLayer.lineWidth = 1.5 / z
        selectedLayer.lineWidth = 2.5 / z
    }

    @objc private func tapped(_ g: UITapGestureRecognizer) {
        onTap?(g.location(in: content))
    }

    @objc private func doubleTapped(_ g: UITapGestureRecognizer) {
        let p = g.location(in: content)
        let target: CGFloat = zoomScale < minimumZoomScale * 2.5 ? min(zoomScale * 4, maximumZoomScale) : minimumZoomScale
        let size = CGSize(width: bounds.width / target, height: bounds.height / target)
        zoom(to: CGRect(x: p.x - size.width / 2, y: p.y - size.height / 2, width: size.width, height: size.height),
             animated: true)
    }
}
