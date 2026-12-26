// A track has one outstanding bridge call. Only the newest intent can
// publish a result. Toggle actions are ordered barriers between slider edits.
struct PlaybackOrder {
    struct Request {
        let serial: Int
        let command: PlayerCommand
        let value: Double
    }

    private var pending: [Request] = []
    private var active: Int?
    private var serial = 0

    mutating func enqueue(_ command: PlayerCommand, value: Double = 0) {
        guard value.isFinite else { return }
        if command == .snapshot && (active != nil || !pending.isEmpty) { return }
        if command == .seek || command == .volume {
            if let last = pending.last, last.command == command { pending.removeLast() }
        }
        serial += 1
        pending.append(Request(serial: serial, command: command, value: value))
    }

    mutating func begin() -> Request? {
        guard active == nil, !pending.isEmpty else { return nil }
        let next = pending.removeFirst()
        active = next.serial
        return next
    }

    func isActive(_ request: Request) -> Bool { active == request.serial }

    func accepts(_ request: Request) -> Bool {
        active == request.serial && serial == request.serial
    }

    mutating func finish(_ request: Request) {
        if active == request.serial { active = nil }
    }

    mutating func invalidate() {
        active = nil
        pending.removeAll()
    }
}

// WKNavigation callbacks can arrive after stopLoading, even on the same URL.
struct NavigationOrder<Load: AnyObject> {
    var current: Load?

    mutating func complete(_ load: Load?) -> Bool {
        guard let load, current === load else { return false }
        current = nil
        return true
    }
}
