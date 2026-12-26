import Foundation
import Testing
@testable import Lunely

@Test func rapidControlsSupersedeSnapshotsAndKeepToggleOrder() throws {
    var order = PlaybackOrder()
    func begin() throws -> PlaybackOrder.Request {
        let request = order.begin()
        return try #require(request)
    }
    order.enqueue(.snapshot)
    let old = try begin()
    order.enqueue(.seek, value: 10)
    order.enqueue(.seek, value: 70)
    order.enqueue(.snapshot)
    order.enqueue(.toggle)
    order.enqueue(.volume, value: 0.4)
    order.enqueue(.volume, value: 0.8)
    #expect(!order.accepts(old))
    #expect(order.begin() == nil)
    order.finish(old)
    let seek = try begin()
    #expect(seek.command == .seek && seek.value == 70)
    #expect(!order.accepts(seek))
    order.finish(seek)
    let toggle = try begin()
    #expect(toggle.command == .toggle)
    order.finish(toggle)
    let volume = try begin()
    #expect(volume.value == 0.8 && order.accepts(volume))
    order.invalidate()
    order.enqueue(.snapshot)
    let fresh = try begin()
    order.finish(volume)
    #expect(!order.accepts(volume) && order.accepts(fresh))
}

@Test func obsoleteNavigationCannotFinishOrFailTheNewTrack() {
    let slow = NSObject(), fast = NSObject()
    var order = NavigationOrder(current: slow)
    order.current = fast
    let acceptedOld = order.complete(slow)
    let acceptedNil = order.complete(nil)
    #expect(!acceptedOld && !acceptedNil && order.current === fast)
    let acceptedNew = order.complete(fast)
    let repeated = order.complete(fast)
    #expect(acceptedNew && !repeated)
}

@Test func failedAndInterruptedSwitchesCannotReuseAccountScope() {
    var scope = AccountScope()
    _ = scope.transition(to: .checking)
    let first = scope.generation
    let invalidate = scope.transition(to: .signedIn)
    #expect(!invalidate && scope.generation == first)
    scope.openChooser()
    _ = scope.transition(to: .unchecked)
    #expect(scope.generation != first)
    _ = scope.transition(to: .checking)
    let pending = scope.generation
    let cancelled = scope.needsRecheckOnDismiss()
    #expect(cancelled)
    _ = scope.transition(to: .checking)
    #expect(scope.generation != pending)
    let failed = scope.transition(to: .unavailable)
    #expect(failed && scope.status == .unavailable)
    scope.openChooser()
    _ = scope.transition(to: .checking)
    _ = scope.transition(to: .signedIn)
    scope.completeChooser()
    let recheck = scope.needsRecheckOnDismiss()
    #expect(!recheck && scope.status == .signedIn)
    let signedOut = scope.transition(to: .signedOut)
    #expect(signedOut)
}

@Test @MainActor func cacheKeepsPagesUntilEditExpiryOrAccountChange() async throws {
    let store = CatalogCache()
    let key = CatalogCache.Key(route: .library(.songs), generation: UUID(), signedIn: true)
    let other = CatalogCache.Key(route: key.route, generation: UUID(), signedIn: true)
    let item = CatalogItem(key: "abcdefghijk", kind: .song, title: "Example")
    let first = try await store.load(key, cursor: nil, previous: CatalogPage()) {
        CatalogPage(shelves: [Shelf(title: "", items: [item])], continuation: "1")
    }
    store.remember(180, for: key)
    #expect(store[key]?.offset == 180)
    #expect(store[key]?.page.continuation == "1" && store[other] == nil)
    #expect(first.fresh(at: first.date.addingTimeInterval(299)))
    #expect(!first.fresh(at: first.date.addingTimeInterval(300)))
    let search = CatalogCache.Key(route: .search("Example", nil), generation: key.generation, signedIn: true)
    _ = try await store.load(search, cursor: nil, previous: CatalogPage()) { first.page }
    store.invalidateAccountPages()
    #expect(store[key] == nil && store[search] != nil)
    store.removeAll()
    #expect(store[search] == nil)
}

@Test @MainActor func concurrentLoadsShareOneResultAndCannotRepopulateAfterSignOut() async throws {
    let store = CatalogCache()
    let key = CatalogCache.Key(route: .home, generation: UUID(), signedIn: true)
    var reads = 0
    var release: CheckedContinuation<Void, Never>?
    let initial = Task {
        try await store.load(key, cursor: nil, previous: CatalogPage()) {
            reads += 1
            await withCheckedContinuation { release = $0 }
            return CatalogPage(continuation: "1")
        }
    }
    while release == nil { await Task.yield() }
    let unblock = Task { release?.resume() }
    let second = try await store.load(key, cursor: nil, previous: CatalogPage()) {
        reads += 1
        return CatalogPage()
    }
    _ = await unblock.value
    let first = try await initial.value
    #expect(reads == 1 && first.page.continuation == second.page.continuation)
    do {
        _ = try await store.load(key, cursor: "1", previous: first.page) {
            store.removeAll()
            return CatalogPage()
        }
        Issue.record("An invalidated read succeeded")
    } catch is CancellationError {}
    #expect(store[key] == nil)
}
