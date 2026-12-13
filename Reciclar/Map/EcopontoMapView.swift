import ReciclarCore
import MapKit
import SwiftUI
import UIKit

struct EcopontoMapView: UIViewRepresentable {
    var index: SpatialIndex
    var revision: Int
    var filter: LocationFilter
    @Binding var selectedID: Ecoponto.ID?
    var returnPoints: [ReturnPoint]
    @Binding var selectedReturnPoint: ReturnPoint?
    @Binding var region: MKCoordinateRegion
    var showsUserLocation: Bool
    var reduceMotion: Bool
    var onUserInteraction: () -> Void
    var attributionBottomInset: CGFloat
    var favourites: Set<String>

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView(frame: .zero)
        map.delegate = context.coordinator
        let configuration = MKStandardMapConfiguration()
        configuration.pointOfInterestFilter = .excludingAll
        map.preferredConfiguration = configuration
        map.showsCompass = false
        map.showsUserLocation = showsUserLocation
        map.insetsLayoutMarginsFromSafeArea = false
        map.directionalLayoutMargins = NSDirectionalEdgeInsets(
            top: 0,
            leading: 16,
            bottom: attributionBottomInset,
            trailing: 16
        )
        map.register(EcopontoMarkerView.self, forAnnotationViewWithReuseIdentifier: EcopontoMarkerView.reuseID)
        map.register(EcopontoClusterView.self, forAnnotationViewWithReuseIdentifier: EcopontoClusterView.reuseID)
        map.register(EcopontoClusterView.self, forAnnotationViewWithReuseIdentifier: ViewportClusterAnnotation.reuseID)
        map.register(ReturnPointMarkerView.self, forAnnotationViewWithReuseIdentifier: ReturnPointMarkerView.reuseID)
        map.register(ReturnPointClusterView.self, forAnnotationViewWithReuseIdentifier: ReturnPointClusterView.reuseID)
        map.setRegion(region, animated: false)
        return map
    }

    func updateUIView(_ map: MKMapView, context: Context) {
        context.coordinator.parent = self
        map.showsUserLocation = showsUserLocation
        map.directionalLayoutMargins = NSDirectionalEdgeInsets(
            top: 0,
            leading: 16,
            bottom: attributionBottomInset,
            trailing: 16
        )
        // Only apply a new requested region. SwiftUI updates during a gesture must
        // not send the map back to the last completed viewport.
        if !context.coordinator.matchesLastRegion(region) {
            context.coordinator.lastRegion = region
            map.setRegion(region, animated: !reduceMotion)
        }
        context.coordinator.syncVisibleAnnotations(on: map)
        context.coordinator.syncReturnPoints(returnPoints, on: map)
        syncSelection(on: map)
        context.coordinator.updateEmphasis(on: map)
    }

    private func syncSelection(on map: MKMapView) {
        let current = map.selectedAnnotations.first
        if let selectedID,
           let annotation = map.annotations.compactMap({ $0 as? EcopontoAnnotation }).first(where: { $0.ecoponto.id == selectedID }) {
            if current !== annotation {
                map.selectAnnotation(annotation, animated: !reduceMotion)
            }
        } else if let selectedReturnPoint,
                  let annotation = map.annotations.compactMap({ $0 as? ReturnPointAnnotation }).first(where: { $0.point.id == selectedReturnPoint.id }) {
            if current !== annotation {
                map.selectAnnotation(annotation, animated: !reduceMotion)
            }
        } else if let current, selectedID == nil, selectedReturnPoint == nil {
            map.deselectAnnotation(current, animated: !reduceMotion)
        }
    }

    final class Coordinator: NSObject, MKMapViewDelegate {
        var parent: EcopontoMapView
        var lastRegion: MKCoordinateRegion

        func matchesLastRegion(_ region: MKCoordinateRegion) -> Bool {
            region.center.latitude == lastRegion.center.latitude
                && region.center.longitude == lastRegion.center.longitude
                && region.span.latitudeDelta == lastRegion.span.latitudeDelta
                && region.span.longitudeDelta == lastRegion.span.longitudeDelta
        }

        var index = SpatialIndex()
        var revision = -1
        var filter = LocationFilter()
        private let worker = MapPreparationWorker()
        private var renderTask: Task<Void, Never>?
        private var renderBounds: GeographicBounds?
        private var renderRevision = -1
        private var generation = 0
        private var returnPointIDs: [ReturnPoint.ID] = []

        init(parent: EcopontoMapView) {
            self.parent = parent
            self.lastRegion = parent.region
        }

        func syncVisibleAnnotations(on map: MKMapView) {
            if parent.revision != revision {
                index = parent.index
                revision = parent.revision
            }
            let filterChanged = filter != parent.filter
            filter = parent.filter

            let bounds = GeographicBounds(
                center: Coordinate(latitude: map.region.center.latitude, longitude: map.region.center.longitude),
                latitudeDelta: map.region.span.latitudeDelta,
                longitudeDelta: map.region.span.longitudeDelta
            )
            guard filterChanged || bounds != renderBounds || revision != renderRevision else { return }
            renderBounds = bounds
            renderRevision = revision
            renderTask?.cancel()
            generation += 1
            let currentGeneration = generation
            let currentIndex = index
            let currentFilter = filter
            let span = map.region.span.latitudeDelta
            renderTask = Task { [weak self, weak map] in
                guard let self else { return }
                let items = await self.worker.items(
                    index: currentIndex,
                    bounds: bounds,
                    latitudeSpan: span,
                    filter: currentFilter
                )
                guard !Task.isCancelled, currentGeneration == self.generation, let map else { return }
                self.apply(items, on: map)
            }
        }

        /// Return points are few per viewport, so MapKit clusters them on its own.
        func syncReturnPoints(_ points: [ReturnPoint], on map: MKMapView) {
            let ids = points.map(\.id)
            guard ids != returnPointIDs else { return }
            returnPointIDs = ids
            let existing = map.annotations.compactMap { $0 as? ReturnPointAnnotation }
            let wanted = Set(ids)
            let kept = Set(existing.map(\.point.id))
            let stale = existing.filter { !wanted.contains($0.point.id) }
            if !stale.isEmpty { map.removeAnnotations(stale) }
            let added = points.filter { !kept.contains($0.id) }.map(ReturnPointAnnotation.init(point:))
            if !added.isEmpty { map.addAnnotations(added) }
        }

        private func apply(_ items: [MapPresentationItem], on map: MKMapView) {
            let existingPins = map.annotations.compactMap { $0 as? EcopontoAnnotation }
            let existingClusters = map.annotations.compactMap { $0 as? ViewportClusterAnnotation }
            let pinsByID = Dictionary(existingPins.map { ($0.ecoponto.id, $0) }, uniquingKeysWith: { _, last in last })
            let clustersByID = Dictionary(existingClusters.map { ($0.clusterID, $0) }, uniquingKeysWith: { _, last in last })
            var nextPinIDs = Set<String>()
            var nextClusterIDs = Set<String>()
            var pinsToAdd: [EcopontoAnnotation] = []
            var clustersToAdd: [ViewportClusterAnnotation] = []

            for item in items {
                switch item {
                case .pin(let location):
                    nextPinIDs.insert(location.id)
                    if let existing = pinsByID[location.id] {
                        if existing.ecoponto != location { existing.ecoponto = location }
                        if let view = map.view(for: existing) as? EcopontoMarkerView {
                            view.apply(location: location, filter: parent.filter)
                        }
                    } else {
                        pinsToAdd.append(EcopontoAnnotation(ecoponto: location))
                    }
                case .cluster(let id, let coordinate, let count):
                    nextClusterIDs.insert(id)
                    if let existing = clustersByID[id] {
                        existing.coordinate = CLLocationCoordinate2D(
                            latitude: coordinate.latitude,
                            longitude: coordinate.longitude
                        )
                        existing.count = count
                        if let view = map.view(for: existing) as? EcopontoClusterView {
                            view.applyCount(count)
                        }
                    } else {
                        clustersToAdd.append(ViewportClusterAnnotation(id: id, coordinate: coordinate, count: count))
                    }
                }
            }

            let pinsToRemove = existingPins.filter { !nextPinIDs.contains($0.ecoponto.id) }
            let clustersToRemove = existingClusters.filter { !nextClusterIDs.contains($0.clusterID) }
            if !pinsToRemove.isEmpty || !clustersToRemove.isEmpty {
                map.removeAnnotations(pinsToRemove + clustersToRemove)
            }
            if !pinsToAdd.isEmpty {
                map.addAnnotations(pinsToAdd)
            }
            if !clustersToAdd.isEmpty {
                map.addAnnotations(clustersToAdd)
            }
        }

        private var lastSelection: String?
        private var lastSaved: Set<String> = []

        func updateEmphasis(on map: MKMapView) {
            let selected = parent.selectedID ?? parent.selectedReturnPoint?.id
            guard lastSelection != selected || lastSaved != parent.favourites else { return }
            lastSelection = selected
            lastSaved = parent.favourites
            for annotation in map.annotations {
                if let view = map.view(for: annotation) { decorate(view) }
            }
        }

        private func decorate(_ view: MKAnnotationView) {
            guard let id = (view.annotation as? EcopontoAnnotation)?.ecoponto.id
                    ?? (view.annotation as? ReturnPointAnnotation)?.point.id else { return }
            view.decorate(saved: lastSaved.contains(id), selected: id == lastSelection,
                          dim: lastSelection != nil && lastSelection != id, animated: !parent.reduceMotion)
        }

        func mapView(_ mapView: MKMapView, didAdd views: [MKAnnotationView]) {
            for view in views {
                decorate(view)
                if !parent.reduceMotion, view is EcopontoClusterView || view is ReturnPointClusterView {
                    let fade = CABasicAnimation(keyPath: "opacity")
                    fade.fromValue = 0
                    fade.toValue = 1
                    fade.duration = 0.18
                    view.layer.add(fade, forKey: "appear")
                }
            }
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            if annotation is MKUserLocation { return nil }
            if let cluster = annotation as? MKClusterAnnotation, cluster.memberAnnotations.first is ReturnPointAnnotation {
                let view = mapView.dequeueReusableAnnotationView(
                    withIdentifier: ReturnPointClusterView.reuseID,
                    for: annotation
                ) as? ReturnPointClusterView
                view?.applyCount(cluster.memberAnnotations.count)
                return view
            }
            if annotation is ReturnPointAnnotation {
                return mapView.dequeueReusableAnnotationView(withIdentifier: ReturnPointMarkerView.reuseID, for: annotation)
            }
            if annotation is MKClusterAnnotation || annotation is ViewportClusterAnnotation {
                let identifier = annotation is ViewportClusterAnnotation
                    ? ViewportClusterAnnotation.reuseID
                    : EcopontoClusterView.reuseID
                let view = mapView.dequeueReusableAnnotationView(
                    withIdentifier: identifier,
                    for: annotation
                ) as? EcopontoClusterView
                view?.apply(annotation)
                return view
            }
            let view = mapView.dequeueReusableAnnotationView(
                withIdentifier: EcopontoMarkerView.reuseID,
                for: annotation
            ) as? EcopontoMarkerView
            if let pin = annotation as? EcopontoAnnotation {
                view?.apply(location: pin.ecoponto, filter: parent.filter)
            }
            return view
        }

        func mapView(_ mapView: MKMapView, didSelect view: MKAnnotationView) {
            if let cluster = view.annotation as? MKClusterAnnotation {
                mapView.deselectAnnotation(cluster, animated: false)
                let rect = boundingRect(for: cluster.memberAnnotations)
                mapView.setVisibleMapRect(
                    rect,
                    edgePadding: UIEdgeInsets(top: 90, left: 40, bottom: 140, right: 40),
                    animated: !parent.reduceMotion
                )
                return
            }
            if let cluster = view.annotation as? ViewportClusterAnnotation {
                mapView.deselectAnnotation(cluster, animated: false)
                let span = MKCoordinateSpan(
                    latitudeDelta: max(mapView.region.span.latitudeDelta / 3.2, 0.012),
                    longitudeDelta: max(mapView.region.span.longitudeDelta / 3.2, 0.012)
                )
                mapView.setRegion(MKCoordinateRegion(center: cluster.coordinate, span: span), animated: !parent.reduceMotion)
                return
            }
            if let pin = view.annotation as? EcopontoAnnotation {
                parent.selectedID = pin.ecoponto.id
            } else if let pin = view.annotation as? ReturnPointAnnotation {
                parent.selectedReturnPoint = pin.point
            }
        }

        func mapView(_ mapView: MKMapView, didDeselect view: MKAnnotationView) {
            if let pin = view.annotation as? EcopontoAnnotation, parent.selectedID == pin.ecoponto.id {
                parent.selectedID = nil
            } else if let pin = view.annotation as? ReturnPointAnnotation, parent.selectedReturnPoint?.id == pin.point.id {
                parent.selectedReturnPoint = nil
            }
        }

        func mapView(_ mapView: MKMapView, regionWillChangeAnimated animated: Bool) {
            let recognizers = (mapView.gestureRecognizers ?? []) + mapView.subviews.flatMap { $0.gestureRecognizers ?? [] }
            if recognizers.contains(where: { $0.state == .began || $0.state == .changed }) {
                parent.onUserInteraction()
            }
        }

        func mapView(_ mapView: MKMapView, regionDidChangeAnimated animated: Bool) {
            lastRegion = mapView.region
            parent.region = mapView.region
            syncVisibleAnnotations(on: mapView)
        }

        private func boundingRect(for annotations: [MKAnnotation]) -> MKMapRect {
            annotations.reduce(MKMapRect.null) { rect, annotation in
                let point = MKMapPoint(annotation.coordinate)
                let item = MKMapRect(x: point.x, y: point.y, width: 1, height: 1)
                return rect.isNull ? item : rect.union(item)
            }
        }
    }
}

final class ViewportClusterAnnotation: NSObject, MKAnnotation {
    static let reuseID = "ecoponto-viewport-cluster"
    let clusterID: String
    var count: Int
    dynamic var coordinate: CLLocationCoordinate2D
    var title: String? { "\(count) ecopontos" }

    init(id: String, coordinate: Coordinate, count: Int) {
        self.clusterID = id
        self.count = count
        self.coordinate = CLLocationCoordinate2D(latitude: coordinate.latitude, longitude: coordinate.longitude)
    }
}

final class EcopontoAnnotation: NSObject, MKAnnotation {
    var ecoponto: Ecoponto {
        didSet { coordinate = CLLocationCoordinate2D(latitude: ecoponto.coordinate.latitude, longitude: ecoponto.coordinate.longitude) }
    }
    dynamic var coordinate: CLLocationCoordinate2D
    var title: String? { ecoponto.displayName }
    var subtitle: String? { ecoponto.placeLine }

    init(ecoponto: Ecoponto) {
        self.ecoponto = ecoponto
        self.coordinate = CLLocationCoordinate2D(latitude: ecoponto.coordinate.latitude, longitude: ecoponto.coordinate.longitude)
    }
}

final class EcopontoMarkerView: MKAnnotationView {
    static let reuseID = "ecoponto-marker"
    private let glyph = UIImageView()
    private let status = UIImageView()

    override init(annotation: MKAnnotation?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        clusteringIdentifier = "ecoponto"
        collisionMode = .circle
        displayPriority = .defaultHigh
        isAccessibilityElement = true
        accessibilityTraits = [.button]
        bounds = CGRect(x: 0, y: 0, width: 32, height: 32)
        centerOffset = CGPoint(x: 0, y: -16)
        layer.cornerRadius = 16
        layer.borderWidth = 2
        layer.borderColor = UIColor.white.cgColor
        layer.shadowOpacity = 0.2
        layer.shadowRadius = 3
        layer.shadowOffset = CGSize(width: 0, height: 2)
        glyph.frame = bounds
        glyph.contentMode = .center
        glyph.tintColor = .white
        status.frame = CGRect(x: 19, y: 19, width: 16, height: 16)
        status.layer.cornerRadius = 8
        status.backgroundColor = .white
        addSubview(glyph)
        addSubview(status)
    }

    required init?(coder: NSCoder) { nil }

    func apply(location: Ecoponto, filter: LocationFilter) {
        let space = MapPinPresentation.status(for: location, filter: filter)
        let symbol: String
        switch space.availability {
        case .available: symbol = "checkmark"
        case .noSpace: symbol = "xmark"
        case .unknown: symbol = "questionmark"
        }
        let material: String?
        if filter.requiredTokens.count == 1, case .stream(let stream) = filter.requiredTokens.first {
            material = WasteCategoryPresentation.symbol(for: stream)
        } else { material = nil }
        glyph.image = UIImage(systemName: material ?? symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .bold))
        status.isHidden = material == nil
        status.image = UIImage(systemName: MapPalette.symbolName(for: space.availability))
        backgroundColor = MapPalette.pinUIColor(for: space.availability)
        status.tintColor = backgroundColor
        accessibilityLabel = MapPinPresentation.accessibilityLabel(for: location, status: space)
    }
}

final class EcopontoClusterView: MKAnnotationView {
    static let reuseID = "ecoponto-cluster"
    private let pinView = UIView()
    private let countLabel = UILabel()
    private let pinSize: CGFloat = 38

    override init(annotation: MKAnnotation?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        displayPriority = .defaultHigh
        collisionMode = .circle
        canShowCallout = false
        build()
        bounds = CGRect(x: 0, y: 0, width: pinSize, height: pinSize)
        centerOffset = CGPoint(x: 0, y: -pinSize / 2)
    }

    required init?(coder: NSCoder) {
        nil
    }

    override func prepareForDisplay() {
        super.prepareForDisplay()
        apply(annotation)
    }

    func apply(_ annotation: MKAnnotation?) {
        if let cluster = annotation as? ViewportClusterAnnotation {
            applyCount(cluster.count)
            return
        }
        let count = (annotation as? MKClusterAnnotation)?.memberAnnotations.count ?? 0
        applyCount(count)
    }

    func applyCount(_ count: Int) {
        countLabel.text = "\(count)"
        accessibilityLabel = "Grupo de \(count) ecopontos"
    }

    private func build() {
        pinView.backgroundColor = MapPalette.clusterUIColor
        pinView.layer.cornerRadius = pinSize / 2
        pinView.layer.borderWidth = 2
        pinView.layer.borderColor = UIColor.systemBackground.cgColor
        pinView.layer.shadowColor = UIColor.black.cgColor
        pinView.layer.shadowOpacity = 0.22
        pinView.layer.shadowRadius = 4
        pinView.layer.shadowOffset = CGSize(width: 0, height: 2)
        pinView.frame = CGRect(x: 0, y: 0, width: pinSize, height: pinSize)

        countLabel.font = UIFontMetrics(forTextStyle: .headline).scaledFont(
            for: .systemFont(ofSize: 16, weight: .bold),
            maximumPointSize: 22
        )
        countLabel.adjustsFontForContentSizeCategory = true
        countLabel.textColor = .white
        countLabel.textAlignment = .center
        countLabel.adjustsFontSizeToFitWidth = true
        countLabel.minimumScaleFactor = 0.7
        countLabel.frame = pinView.bounds

        addSubview(pinView)
        pinView.addSubview(countLabel)
    }
}

private extension MKAnnotationView {
    func decorate(saved: Bool, selected: Bool, dim: Bool, animated: Bool) {
        let tag = 1601
        if saved, viewWithTag(tag) == nil {
            let star = UIImageView(image: UIImage(systemName: "star.fill"))
            star.tag = tag
            star.tintColor = .systemOrange
            star.backgroundColor = .systemBackground
            star.layer.cornerRadius = 9
            star.contentMode = .center
            star.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 11)
            star.frame = CGRect(x: -5, y: -5, width: 18, height: 18)
            addSubview(star)
        }
        if !saved { viewWithTag(tag)?.removeFromSuperview() }
        accessibilityValue = saved ? "Favorito" : nil
        let scale = selected ? 1.22 : 1.0
        let opacity: CGFloat = dim ? 0.52 : 1
        guard alpha != opacity || transform.a != scale else { return }
        UIView.animate(withDuration: animated ? 0.22 : 0, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
            self.transform = CGAffineTransform(scaleX: scale, y: scale)
            self.alpha = opacity
        }
    }
}
