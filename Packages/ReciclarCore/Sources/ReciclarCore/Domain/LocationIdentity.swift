extension LocationSnapshot {
    mutating func applyIdentityRenames(_ renames: [String: String], locations all: inout [String: Ecoponto]) {
        guard !renames.isEmpty else { return }
        for (legacy, published) in renames {
            all.removeValue(forKey: legacy)
            removedLocationIDs.remove(legacy)
            removedLocationIDs.remove(published)
            identityRenames[legacy] = published
        }
        for index in cachedAreas.indices {
            var ids = cachedAreas[index].locationIDs
            var changed = false
            for (legacy, published) in renames where ids.contains(legacy) {
                ids.remove(legacy)
                if let coordinate = all[published]?.coordinate, cachedAreas[index].bounds.contains(coordinate) {
                    ids.insert(published)
                }
                changed = true
            }
            if changed { cachedAreas[index].locationIDs = ids }
        }
        if communityEvents.contains(where: { renames[$0.ecopontoID] != nil }) {
            communityEvents = communityEvents.map { event in
                guard let published = renames[event.ecopontoID] else { return event }
                var updated = event
                updated.ecopontoID = published
                return updated
            }
        }
    }
}
