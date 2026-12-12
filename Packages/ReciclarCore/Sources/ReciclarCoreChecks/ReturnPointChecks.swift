import Foundation
import ReciclarCore

func runReturnPointChecks() async -> [String] {
    var failures: [String] = []
    func check(_ value: Bool, _ message: String) { if !value { failures.append(message) } }

    // Wire shape of GET /v1/return-points/tiles/11/972/784 (synthetic values).
    let tile = SlippyTileCoordinate(z: 11, x: 972, y: 784)
    func body(tile: SlippyTileCoordinate = tile, latitude: Double = 38.7071, type: String = "automatic") -> Data {
        Data("""
        {"sync_token":"2026-12-10T02:00:00.000Z","tile":{"z":\(tile.z),"x":\(tile.x),"y":\(tile.y)},
         "bbox":[-9.140625,38.685509760012,-8.96484375,38.82259097617711],
         "return_points":[
          {"id":"rc_0000000000000000000a","name":"Mercado Exemplo","type":"\(type)","latitude":\(latitude),"longitude":-9.1366,
           "district":"LISBOA","municipality":"LISBOA","locality":"Lisboa","address":"Rua Exemplo 1, Lisboa",
           "postal_code":"1100-001","opening_hours":"Seg-Dom: 08:00 - 21:00","updated_at":"2026-12-10T02:00:00.000Z"},
          {"id":"rc_0000000000000000000b","name":"Quiosque Exemplo","type":"kiosk","latitude":38.71,"longitude":-9.13,
           "locality":" ","updated_at":"2026-12-10T02:00:00.000Z"}
         ]}
        """.utf8)
    }

    let client = HTTPReciclarClient(
        configuration: ReciclarAPIConfiguration(baseURL: ReciclarAPIConfiguration.productionBaseURL, session: stubSession()),
        versionHeader: "1.1.0 (6)"
    )
    StubURLProtocol.lock.withLock { StubURLProtocol.handler = { _ in (200, body()) } }
    do {
        let page = try await client.fetchReturnPointTile(tile)
        var shop = page.points[0]
        shop.openingHours = "Seg-Sex: 07:00 - 17:30 | Sáb: 07:00 - 13:00"
        let saturday = try Date("2026-12-12T07:00:00Z", strategy: .iso8601)
        check(shop.schedule(at: saturday) == .open(until: "13:00"), "opening label shows closing time for the matching day")
        check(shop.isOpen(at: saturday) == true, "opens at start of Saturday shift")
        check(shop.isOpen(at: saturday.addingTimeInterval(6 * 3600)) == false, "closing time excluded")
        check(shop.isOpen(at: saturday.addingTimeInterval(86400)) == false, "Sunday omitted")
        shop.openingHours = "Seg-Dom: 08:00 - 21:00 | exceto feriados"
        check(shop.isOpen(at: saturday) == nil, "unsupported exceptions are not guessed")
        let saved = try JSONEncoder().encode(page.points)
        let restored = try JSONDecoder().decode([ReturnPoint].self, from: saved)
        check(restored == page.points, "saved returns preserve kind, address and hours")
        let url = StubURLProtocol.lock.withLock { StubURLProtocol.lastURL }
        check(url == "https://ecopontos-api.rgllm.workers.dev/v1/return-points/tiles/11/972/784", "return point tile path")
        check(page.points.count == 2, "both return points decoded")
        let first = page.points.first
        check(first?.kind == .automatic, "type maps to kind")
        check(first?.postalCode == "1100-001", "postal code kept")
        check(first?.placeLine == "1100-001 Lisboa", "place line is postal code and locality")
        check(first?.openingHours == "Seg-Dom: 08:00 - 21:00", "opening hours kept as text")
        check(page.points.last?.locality == nil, "blank locality is absent")
        check(page.points.last?.placeLine == nil, "no place line without postal code or locality")
    } catch {
        failures.append("return point tile decodes: \(error)")
    }

    for (label, payload) in [
        ("unknown type", body(type: "drone")),
        ("invalid coordinate", body(latitude: 200)),
        ("another tile", body(tile: SlippyTileCoordinate(z: 11, x: 1, y: 1))),
    ] {
        StubURLProtocol.lock.withLock { StubURLProtocol.handler = { _ in (200, payload) } }
        do {
            _ = try await client.fetchReturnPointTile(tile)
            failures.append("\(label) rejects the whole tile")
        } catch {
            check(error as? ReciclarAPIError == .invalidResponse, "\(label) is an invalid response")
        }
    }
    StubURLProtocol.lock.withLock { StubURLProtocol.handler = nil }

    // Repository: freshness, forced refresh, bounds, 404, and backoff.
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    let mock = MockReciclarClient(clock: { start })
    let repository = ReturnPointRepository(client: mock)
    let near = GeographicBounds(center: Coordinate(latitude: 10, longitude: 10), latitudeDelta: 0.05, longitudeDelta: 0.05)
    do {
        try await repository.refresh(near, now: start)
        let calls = await mock.returnPointCalls
        check(calls >= 1, "first refresh fetches tiles")
        check(await repository.points(in: near).count == DevelopmentFixtures.returnPoints.count, "fixture points in view")
        try await repository.refresh(near, now: start.addingTimeInterval(60))
        check(await mock.returnPointCalls == calls, "fresh tiles are reused")
        try await repository.refresh(near, now: start.addingTimeInterval(60), force: true)
        check(await mock.returnPointCalls == calls * 2, "forced refresh fetches again")
        try await repository.refresh(near, now: start.addingTimeInterval(60 + MapTilePolicy.freshness))
        check(await mock.returnPointCalls == calls * 3, "stale tiles are fetched again")
        let corner = GeographicBounds(minLatitude: 9.999, maxLatitude: 10.0, minLongitude: 9.999, maxLongitude: 10.0)
        check(await repository.points(in: corner).isEmpty, "points outside the bounds are left out")
    } catch {
        failures.append("return point repository refresh: \(error)")
    }

    let failing = MockReciclarClient(clock: { start })
    let backoff = ReturnPointRepository(client: failing)
    await failing.setNextError(.unavailable)
    do {
        try await backoff.refresh(near, now: start)
        failures.append("a failed tile surfaces the error")
    } catch {
        check(error as? ReciclarAPIError == .unavailable, "failure keeps the API error")
    }
    let afterFailure = await failing.returnPointCalls
    do {
        try await backoff.refresh(near, now: start.addingTimeInterval(10))
        check(await failing.returnPointCalls == afterFailure, "no request while backing off")
        try await backoff.refresh(near, now: start.addingTimeInterval(MapTilePolicy.backoffMinimum))
        check(await failing.returnPointCalls > afterFailure, "retries after the backoff")
        check(!(await backoff.points(in: near)).isEmpty, "recovered tiles show their points")
    } catch {
        failures.append("return point backoff recovery: \(error)")
    }

    let missing = MockReciclarClient(clock: { start })
    await missing.setNextError(.notFound)
    let absent = ReturnPointRepository(client: missing)
    do {
        try await absent.refresh(near, now: start)
    } catch {
        failures.append("a 404 tile is empty, not a failure: \(error)")
    }
    return failures
}
