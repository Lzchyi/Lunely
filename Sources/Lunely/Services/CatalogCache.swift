import Foundation

// One memory-only store for the window. Never retain a WebKit document in
// a completed entry. A second viewer can join a request already in progress.
@MainActor
final class CatalogCache {
    struct Key: Hashable {
        let route: CatalogRequest
        let generation: UUID
        let signedIn: Bool
        var personal: Bool { signedIn && route.accountURL != nil }
    }

    struct Entry {
        let page: CatalogPage
        let date: Date
        var offset: CGFloat = 0
        func fresh(at now: Date = Date()) -> Bool { now.timeIntervalSince(date) < 300 }
    }

    private struct Flight {
        let cursor: String?
        let task: Task<Entry, Error>
    }

    private var entries: [Key: Entry] = [:]
    private var flights: [Key: Flight] = [:]

    subscript(key: Key) -> Entry? { entries[key] }

    func remember(_ offset: CGFloat, for key: Key) { entries[key]?.offset = offset }

    func invalidateAccountPages() {
        for key in Set(entries.keys).union(flights.keys) where key.personal {
            flights.removeValue(forKey: key)?.task.cancel()
            entries[key] = nil
        }
    }

    func removeAll() {
        for flight in flights.values { flight.task.cancel() }
        flights.removeAll()
        entries.removeAll()
    }

    func load(_ key: Key, cursor: String?, previous: CatalogPage,
              fetch: @escaping @MainActor () async throws -> CatalogPage) async throws -> Entry {
        try Task.checkCancellation()
        if let flight = flights[key] {
            if flight.cursor == cursor { return try await flight.task.value }
            flight.task.cancel()
        }
        let task = Task { @MainActor in
            defer { if !Task.isCancelled { flights[key] = nil } }
            try Task.checkCancellation()
            let result = try await fetch()
            try Task.checkCancellation()
            var page = previous
            if cursor == nil || key.personal { page = result }
            else { page.append(result) }
            let prior = entries[key]
            let date = cursor == nil ? Date() : prior?.date ?? Date()
            let entry = Entry(page: page, date: date, offset: prior?.offset ?? 0)
            entries[key] = entry
            if entries.count > 24, let oldest = entries.min(by: { $0.value.date < $1.value.date }) {
                entries[oldest.key] = nil
            }
            return entry
        }
        flights[key] = Flight(cursor: cursor, task: task)
        return try await task.value
    }
}
