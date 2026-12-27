import CryptoKit
import Foundation

// Save at normal Quit or with separate crash recovery consent. Consume once so it
// cannot reappear after switching accounts or clearing website data.
struct QueueMemory {
    static let preference = "rememberQueue"
    static let recovery = "recoverQueue"
    private static let key = "lastQueue"

    func clear() { defaults.removeObject(forKey: Self.key) }

    func checkpoint(_ queue: PlayQueue, playback: Playback, owner: Owner?) {
        guard defaults.bool(forKey: Self.recovery) else { return }
        save(queue, playback: playback, owner: owner)
    }
    let defaults: UserDefaults

    enum Owner {
        case guest
        case profile(name: String, photo: URL)

        init?(status: AccountStatus, name: String, photo: URL?) {
            switch status {
            case .unchecked, .signedOut: self = .guest
            case .signedIn:
                guard !name.isEmpty, let photo else { return nil }
                self = .profile(name: name, photo: photo)
            default: return nil
            }
        }

        // Match the same profile fields as the edit bridge without saving either.
        func fingerprint(salt: UUID) -> Data {
            switch self {
            case .guest: return Data()
            case .profile(let name, let photo):
                let value = "\(salt)\0\(name)\0\(photo.absoluteString)"
                return Data(SHA256.hash(data: Data(value.utf8)))
            }
        }
    }

    struct Snapshot: Codable {
        let salt: UUID
        let owner: Data
        let songs: [Pin]
        let elapsed: Double
        let duration: Double

        func restore(for profile: Owner?) -> (queue: PlayQueue, playback: Playback)? {
            guard let profile, profile.fingerprint(salt: salt) == owner,
                  !songs.isEmpty, songs.allSatisfy({ MusicSite.isTrackID($0.id) }),
                  duration >= 0, (0...duration).contains(elapsed) else { return nil }
            var queue = PlayQueue()
            queue.replace(with: songs.map(CatalogItem.saved))
            return (queue, Playback(elapsed: elapsed, duration: duration))
        }
    }

    func save(_ queue: PlayQueue, playback: Playback, owner: Owner?) {
        guard defaults.bool(forKey: Self.preference), let owner, queue.current != nil else {
            defaults.removeObject(forKey: Self.key)
            return
        }
        let salt = UUID()
        let songs = queue.songs.dropFirst(queue.index).compactMap(\.pin)
        let duration = playback.duration.isFinite ? max(0, playback.duration) : 0
        let elapsed = (0..<duration).contains(playback.elapsed) ? playback.elapsed : 0
        let snapshot = Snapshot(salt: salt, owner: owner.fingerprint(salt: salt), songs: songs,
                                elapsed: elapsed, duration: duration)
        defaults.set(try? JSONEncoder().encode(snapshot), forKey: Self.key)
    }

    func take() -> Snapshot? {
        guard let data = defaults.data(forKey: Self.key) else { return nil }
        defaults.removeObject(forKey: Self.key)
        guard defaults.bool(forKey: Self.preference) else { return nil }
        return try? JSONDecoder().decode(Snapshot.self, from: data)
    }
}
