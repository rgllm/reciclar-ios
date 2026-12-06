import Foundation

public protocol SnapshotStore: Sendable {
    func load() async throws -> LocationSnapshot?
    func save(_ snapshot: LocationSnapshot) async throws
}

public protocol FavouritesPersisting: Sendable {
    func load() async throws -> [FavouriteRecord]
    func save(_ records: [FavouriteRecord]) async throws
}

public protocol StatsPersisting: Sendable {
    func load() async throws -> CachedCatalogStatistics?
    func save(_ cache: CachedCatalogStatistics) async throws
}

/// Area cache on disk. `area-cache/index.json` holds everything except locations, which live in
/// one file per map tile under `area-cache/locations/`. A save rewrites only the tile files whose
/// locations changed, then the index. Caches from earlier builds are read once and removed after
/// the first save in this format.
public actor DiskSnapshotStore: SnapshotStore {
    private static let legacyFileNames = ["area-cache.json", "location-cache.json"]
    private let root: URL
    private let locationsDirectory: URL
    private let indexURL: URL
    private let legacyFiles: [URL]
    private let encoder = JSONEncoder()
    private var pendingSnapshot: LocationSnapshot?
    private var flushWaiters: [CheckedContinuation<Void, Error>] = []
    /// Tile files as last read or written. Nil when the disk state is unknown, so the next save rewrites all of them.
    private var shards: [String: [Ecoponto]]?
    private var legacyRemoved = false

    public init(directory: URL) {
        root = directory.appendingPathComponent("area-cache", isDirectory: true)
        locationsDirectory = root.appendingPathComponent("locations", isDirectory: true)
        indexURL = root.appendingPathComponent("index.json")
        legacyFiles = Self.legacyFileNames.map { directory.appendingPathComponent($0) }
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = []
    }

    public func load() async throws -> LocationSnapshot? {
        let index = indexURL
        let locations = locationsDirectory
        let legacy = legacyFiles
        // Decode off this actor. A MainActor caller waiting on load() must not
        // run JSONDecoder on the main thread before the map can draw.
        let result = try await Task.detached(priority: .userInitiated) {
            try Self.read(index: index, locations: locations, legacy: legacy)
        }.value
        shards = result?.shards
        return result?.snapshot
    }

    private static func read(
        index: URL,
        locations: URL,
        legacy: [URL]
    ) throws -> (snapshot: LocationSnapshot, shards: [String: [Ecoponto]]?)? {
        let manager = FileManager()
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard manager.fileExists(atPath: index.path) else {
            guard let file = legacy.first(where: { manager.fileExists(atPath: $0.path) }) else { return nil }
            return (try decode(LocationSnapshot.self, from: file, decoder: decoder), nil)
        }
        var snapshot = try decode(LocationSnapshot.self, from: index, decoder: decoder)
        var shards: [String: [Ecoponto]] = [:]
        for file in (try? manager.contentsOfDirectory(at: locations, includingPropertiesForKeys: nil)) ?? []
        where file.pathExtension == "json" {
            // An unreadable tile file is dropped. The next refresh of that tile fetches it again.
            guard let data = try? Data(contentsOf: file),
                  let rows = try? decoder.decode([Ecoponto].self, from: data) else {
                try? manager.removeItem(at: file)
                continue
            }
            shards[file.deletingPathExtension().lastPathComponent] = rows
        }
        snapshot.locations = shards.values.flatMap { $0 }.sorted { $0.id < $1.id }
        return (snapshot, shards)
    }

    private static func decode<T: Decodable>(_ type: T.Type, from file: URL, decoder: JSONDecoder) throws -> T {
        do {
            return try decoder.decode(type, from: Data(contentsOf: file))
        } catch {
            throw CacheError.unreadable
        }
    }

    private static func shardKey(_ location: Ecoponto) -> String {
        guard location.coordinate.isValid else { return "other" }
        let tile = SlippyMapTiles.tile(containing: location.coordinate, zoom: MapTilePolicy.zoom)
        return "\(tile.z)-\(tile.x)-\(tile.y)"
    }

    /// Changed tile files first, then the index, then removals, so a crash leaves at worst extra rows that the next commit prunes.
    private func write(_ snapshot: LocationSnapshot) throws {
        let grouped = Dictionary(grouping: snapshot.locations, by: Self.shardKey)
        let previous = shards
        shards = nil
        for (key, rows) in grouped where previous?[key] != rows {
            try FileStore.writeAtomically(try encoder.encode(rows), to: shardURL(key))
        }
        var index = snapshot
        index.locations = []
        try FileStore.writeAtomically(try encoder.encode(index), to: indexURL)
        let onDisk = previous.map { Array($0.keys) } ?? listedShardKeys()
        for key in onDisk where grouped[key] == nil {
            try? FileManager.default.removeItem(at: shardURL(key))
        }
        shards = grouped
        if !legacyRemoved {
            for file in legacyFiles { try? FileManager.default.removeItem(at: file) }
            legacyRemoved = true
        }
    }

    private func shardURL(_ key: String) -> URL {
        locationsDirectory.appendingPathComponent("\(key).json")
    }

    private func listedShardKeys() -> [String] {
        let files = (try? FileManager.default.contentsOfDirectory(at: locationsDirectory, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" }.map { $0.deletingPathExtension().lastPathComponent }
    }

    public func save(_ snapshot: LocationSnapshot) async throws {
        pendingSnapshot = snapshot
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            Task { await self.enqueue(continuation) }
        }
    }

    private func enqueue(_ continuation: CheckedContinuation<Void, Error>) async {
        flushWaiters.append(continuation)
        guard flushWaiters.count == 1 else { return }
        await pump()
    }

    /// Overlapping saves encode once. A save that arrives before the encode replaces the payload.
    private func pump() async {
        do {
            await Task.yield()
            while true {
                guard let next = pendingSnapshot else { break }
                pendingSnapshot = nil
                await Task.yield()
                if pendingSnapshot != nil { continue }
                try write(next)
            }
            resumeFlush(nil)
        } catch {
            pendingSnapshot = nil
            resumeFlush(error)
        }
    }

    private func resumeFlush(_ error: Error?) {
        let waiters = flushWaiters
        flushWaiters.removeAll()
        for waiter in waiters {
            if let error {
                waiter.resume(throwing: error)
            } else {
                waiter.resume()
            }
        }
    }
}

public actor DiskFavouritesStore: FavouritesPersisting {
    private let fileURL: URL
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    public init(directory: URL) {
        fileURL = directory.appendingPathComponent("favourites.json")
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        decoder.dateDecodingStrategy = .iso8601
    }

    public func load() async throws -> [FavouriteRecord] {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return [] }
        let data = try Data(contentsOf: fileURL)
        return try decoder.decode([FavouriteRecord].self, from: data)
    }

    public func save(_ records: [FavouriteRecord]) async throws {
        try FileStore.writeAtomically(try encoder.encode(records), to: fileURL)
    }
}

public actor DiskStatsStore: StatsPersisting {
    private let fileURL: URL
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    public init(directory: URL) {
        fileURL = directory.appendingPathComponent("stats-cache.json")
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        decoder.dateDecodingStrategy = .iso8601
    }

    public func load() async throws -> CachedCatalogStatistics? {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return nil }
        do {
            let data = try Data(contentsOf: fileURL)
            return try decoder.decode(CachedCatalogStatistics.self, from: data)
        } catch {
            throw CacheError.unreadable
        }
    }

    public func save(_ cache: CachedCatalogStatistics) async throws {
        try FileStore.writeAtomically(try encoder.encode(cache), to: fileURL)
    }
}

public actor InMemorySnapshotStore: SnapshotStore {
    public var snapshot: LocationSnapshot?
    public var failSave = false

    public init(snapshot: LocationSnapshot? = nil) {
        self.snapshot = snapshot
    }

    public func load() async throws -> LocationSnapshot? { snapshot }

    public func save(_ snapshot: LocationSnapshot) async throws {
        if failSave { throw CacheError.unreadable }
        self.snapshot = snapshot
    }
}

public actor InMemoryFavouritesStore: FavouritesPersisting {
    public var records: [FavouriteRecord] = []

    public init(records: [FavouriteRecord] = []) {
        self.records = records
    }

    public func load() async throws -> [FavouriteRecord] { records }

    public func save(_ records: [FavouriteRecord]) async throws {
        self.records = records
    }
}

public actor InMemoryStatsStore: StatsPersisting {
    public var cache: CachedCatalogStatistics?

    public init(cache: CachedCatalogStatistics? = nil) {
        self.cache = cache
    }

    public func load() async throws -> CachedCatalogStatistics? { cache }

    public func save(_ cache: CachedCatalogStatistics) async throws {
        self.cache = cache
    }
}

public enum CacheError: Error, Equatable, Sendable {
    case unreadable
}

enum FileStore {
    static func writeAtomically(_ data: Data, to fileURL: URL) throws {
        let directory = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let tempURL = directory.appendingPathComponent("\(UUID().uuidString).tmp")
        try data.write(to: tempURL, options: .atomic)
        #if os(Linux)
        // replaceItemAt deletes the destination, rewrites the temp with the old bytes, and throws.
        if FileManager.default.fileExists(atPath: fileURL.path) {
            try FileManager.default.removeItem(at: fileURL)
        }
        try FileManager.default.moveItem(at: tempURL, to: fileURL)
        #else
        if FileManager.default.fileExists(atPath: fileURL.path) {
            _ = try FileManager.default.replaceItemAt(fileURL, withItemAt: tempURL)
        } else {
            try FileManager.default.moveItem(at: tempURL, to: fileURL)
        }
        #endif
    }
}

public actor FavouritesStore {
    private let persistence: any FavouritesPersisting
    private var records: [FavouriteRecord] = []

    public init(persistence: any FavouritesPersisting) {
        self.persistence = persistence
    }

    public func load() async {
        records = (try? await persistence.load()) ?? []
    }

    public func identifiers() -> [String] {
        records.map(\.ecopontoID)
    }

    public func contains(_ id: String) -> Bool {
        records.contains { $0.ecopontoID == id }
    }

    public func add(_ id: String, at date: Date) async {
        guard !contains(id) else { return }
        records.append(FavouriteRecord(ecopontoID: id, savedAt: date))
        try? await persistence.save(records)
    }

    public func remove(_ id: String) async {
        records.removeAll { $0.ecopontoID == id }
        try? await persistence.save(records)
    }

    /// Points a saved favourite at the public id of the same ecoponto. Keeps the original save date.
    public func replace(_ id: String, with newID: String) async {
        guard id != newID, let index = records.firstIndex(where: { $0.ecopontoID == id }) else { return }
        let savedAt = records[index].savedAt
        records.remove(at: index)
        if let existing = records.firstIndex(where: { $0.ecopontoID == newID }) {
            if records[existing].savedAt > savedAt {
                records[existing] = FavouriteRecord(ecopontoID: newID, savedAt: savedAt)
            }
        } else {
            records.append(FavouriteRecord(ecopontoID: newID, savedAt: savedAt))
        }
        try? await persistence.save(records)
    }

    public func toggle(_ id: String, at date: Date) async {
        if contains(id) {
            await remove(id)
        } else {
            await add(id, at: date)
        }
    }
}
