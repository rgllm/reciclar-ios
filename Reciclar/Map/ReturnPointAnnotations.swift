import ReciclarCore
import MapKit
import UIKit

final class ReturnPointAnnotation: NSObject, MKAnnotation {
    let point: ReturnPoint
    let coordinate: CLLocationCoordinate2D
    var title: String? { point.name }
    var subtitle: String? { point.kind.portugueseLabel }

    init(point: ReturnPoint) {
        self.point = point
        self.coordinate = CLLocationCoordinate2D(latitude: point.coordinate.latitude, longitude: point.coordinate.longitude)
    }
}

/// A rounded square with a money-back symbol, so it never reads as an ecoponto pin.
/// Lower priority than ecopontos: when they collide, the ecoponto stays.
final class ReturnPointMarkerView: MKAnnotationView {
    static let reuseID = "return-point-marker"
    static let clusteringID = "return-point"
    private let badge = ReturnPointBadge(side: 28, symbolName: "eurosign.arrow.circlepath")

    override init(annotation: MKAnnotation?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        clusteringIdentifier = Self.clusteringID
        collisionMode = .circle
        displayPriority = .defaultLow
        canShowCallout = false
        isAccessibilityElement = true
        accessibilityTraits = [.button]
        addSubview(badge)
        bounds = badge.frame
        centerOffset = CGPoint(x: 0, y: -badge.frame.height / 2)
    }

    required init?(coder: NSCoder) {
        nil
    }

    override var annotation: MKAnnotation? {
        didSet {
            clusteringIdentifier = Self.clusteringID
            guard let point = (annotation as? ReturnPointAnnotation)?.point else { return }
            accessibilityLabel = "\(point.name), \(point.kind.portugueseLabel)"
        }
    }

    override func setSelected(_ selected: Bool, animated: Bool) {
        super.setSelected(selected, animated: animated)
        let transform = selected ? CGAffineTransform(scaleX: 1.12, y: 1.12) : .identity
        if animated, !UIAccessibility.isReduceMotionEnabled {
            UIView.animate(withDuration: 0.18) { self.badge.transform = transform }
        } else {
            badge.transform = transform
        }
    }
}

final class ReturnPointClusterView: MKAnnotationView {
    static let reuseID = "return-point-cluster"
    private let badge = ReturnPointBadge(side: 32, symbolName: nil)

    override init(annotation: MKAnnotation?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        collisionMode = .circle
        displayPriority = .defaultLow
        canShowCallout = false
        isAccessibilityElement = true
        accessibilityTraits = [.button]
        addSubview(badge)
        bounds = badge.frame
        centerOffset = CGPoint(x: 0, y: -badge.frame.height / 2)
    }

    required init?(coder: NSCoder) {
        nil
    }

    override func prepareForDisplay() {
        super.prepareForDisplay()
        applyCount((annotation as? MKClusterAnnotation)?.memberAnnotations.count ?? 0)
    }

    func applyCount(_ count: Int) {
        badge.setCount(count)
        accessibilityLabel = "Grupo de \(count) pontos de devolução"
    }
}

private final class ReturnPointBadge: UIView {
    private let symbolView = UIImageView()
    private let countLabel = UILabel()

    init(side: CGFloat, symbolName: String?) {
        super.init(frame: CGRect(x: 0, y: 0, width: side, height: side))
        isUserInteractionEnabled = false
        backgroundColor = MapPalette.returnPointUIColor
        layer.cornerRadius = side * 0.3
        layer.cornerCurve = .continuous
        layer.borderWidth = 2
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.22
        layer.shadowRadius = 4
        layer.shadowOffset = CGSize(width: 0, height: 2)

        if let symbolName {
            symbolView.image = UIImage(
                systemName: symbolName,
                withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .bold)
            )
            symbolView.tintColor = MapPalette.returnPointInkUIColor
            symbolView.contentMode = .center
            symbolView.frame = bounds
            addSubview(symbolView)
        } else {
            countLabel.font = UIFontMetrics(forTextStyle: .headline).scaledFont(
                for: .systemFont(ofSize: 15, weight: .bold),
                maximumPointSize: 20
            )
            countLabel.adjustsFontForContentSizeCategory = true
            countLabel.textColor = MapPalette.returnPointInkUIColor
            countLabel.textAlignment = .center
            countLabel.adjustsFontSizeToFitWidth = true
            countLabel.minimumScaleFactor = 0.7
            countLabel.frame = bounds.insetBy(dx: 3, dy: 0)
            addSubview(countLabel)
        }
        applyBorderColor()
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: Self, _) in
            view.applyBorderColor()
        }
    }

    required init?(coder: NSCoder) {
        nil
    }

    func setCount(_ count: Int) {
        countLabel.text = "\(count)"
    }

    private func applyBorderColor() {
        layer.borderColor = UIColor.systemBackground.resolvedColor(with: traitCollection).cgColor
    }
}
