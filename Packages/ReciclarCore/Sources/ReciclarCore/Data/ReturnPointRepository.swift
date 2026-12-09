import Foundation

/// Return points for the visible map, one z11 tile per request.
/// Memory only: the URL cache already keeps tile bodies and their ETags across launches,
/// and the server reads these points once a month.
public actor ReturnPointRepository {
    public static let maximumCachedTiles = 81

    private struct CachedTile {
        var points: [ReturnPoint]
        var fetchedAt: Date
    }

    private let client: any ReciclarAPIClient
    private let tileZoom: Int
    private var tiles: [SlippyTileCoordinate: CachedTile] = [:]
    private var retryAfter: Date?
    private var backoffStep = 0

    public init(client: any ReciclarAPIClient, tileZoom: Int = MapTilePolicy.zoom) {
        self.client = client
        self.tileZoom = tileZoom
    }

    /// Loads the tiles covering `bounds` that are missing or older than `MapTilePolicy.freshness`.
    /// While backing off after a failure, a non-forced refresh does nothing.
    public func refresh(_ bounds: GeographicBounds, now: Date, force: Bool = false) async throws {
        if !force, let retryAfter, retryAfter > now { return }
        let wanted = try SlippyMapTiles.covering(bounds, zoom: tileZoom)
        let stale = wanted.filter { tile in
            guard !force, let cached = tiles[tile] else { return true }
            return now.timeIntervalSince(cached.fetchedAt) >= MapTilePolicy.freshness
        }
        guard !stale.isEmpty else { return }

        let client = client
        var failure: Error?
        await withTaskGroup(of: (SlippyTileCoordinate, Result<[ReturnPoint], Error>).self) { group in
            for tile in stale {
                group.addTask {
                    do {
                        return (tile, .success(try await client.fetchReturnPointTile(tile).points))
                    } catch ReciclarAPIError.notFound {
                        // An API without the route has no return points to show.
                        return (tile, .success([]))
                    } catch {
                        return (tile, .failure(error))
                    }
                }
            }
            for await (tile, result) in group {
                switch result {
                case .success(let points):
                    tiles[tile] = CachedTile(points: points, fetchedAt: now)
                case .failure(let error):
                    failure = failure ?? error
                }
            }
        }
        evict()
        try Task.checkCancellation()
        if let failure {
            if failure is CancellationError { throw failure }
            let hint = (failure as? ReciclarAPIError)?.retryAfter
            retryAfter = now.addingTimeInterval(RefreshBackoff.delay(step: backoffStep, retryAfter: hint))
            backoffStep += 1
            throw failure
        }
        retryAfter = nil
        backoffStep = 0
    }

    public func points(in bounds: GeographicBounds) -> [ReturnPoint] {
        tiles.values.flatMap { cached in
            cached.points.filter { bounds.contains($0.coordinate) }
        }
    }

    private func evict() {
        let excess = tiles.count - Self.maximumCachedTiles
        guard excess > 0 else { return }
        let oldest = tiles.sorted { $0.value.fetchedAt < $1.value.fetchedAt }.prefix(excess)
        for (tile, _) in oldest { tiles[tile] = nil }
    }
}
