import Foundation

enum TrackerID: String, CaseIterable, Codable {
    case aniList, myAnimeList, bangumi, shikimori

    var name: String {
        switch self {
        case .aniList: return "AniList"
        case .myAnimeList: return "MyAnimeList"
        case .bangumi: return "Bangumi"
        case .shikimori: return "Shikimori"
        }
    }

    var iconSystemName: String {
        switch self {
        case .aniList: return "a.circle"
        case .myAnimeList: return "m.circle"
        case .bangumi: return "b.circle"
        case .shikimori: return "s.circle"
        }
    }

    var tokenKey: String { "tracker.\(rawValue).token" }
    var loginHelp: String {
        switch self {
        case .aniList: return "Paste an AniList access token (created in AniList developer settings)."
        case .myAnimeList: return "Paste a MyAnimeList OAuth access token."
        case .bangumi: return "Paste a Bangumi access token."
        case .shikimori: return "Paste a Shikimori OAuth access token."
        }
    }
}

struct TrackerSearchResult: Identifiable, Equatable {
    let id: String
    let title: String
    let subtitle: String?
    let coverURL: URL?
}

enum TrackerError: Error, LocalizedError {
    case notLoggedIn
    case network(String)
    case parsing(String)
    case remote(String)

    var errorDescription: String? {
        switch self {
        case .notLoggedIn: return "Log in to this tracker first."
        case .network(let message): return "Network error: \(message)"
        case .parsing(let message): return "Unexpected tracker response: \(message)"
        case .remote(let message): return message
        }
    }
}

/// Common interface implemented by every tracker client.
protocol TrackerService: AnyObject {
    var id: TrackerID { get }

    var isLoggedIn: Bool { get }
    func saveToken(_ token: String)
    func logout()

    func search(title: String, completion: @escaping (Result<[TrackerSearchResult], Error>) -> Void)
    func update(record: TrackRecord, completion: @escaping (Result<Void, Error>) -> Void)
}

extension TrackerService {
    var token: String? { Keychain.get(id.tokenKey) }
    var isLoggedIn: Bool { !(token ?? "").isEmpty }
    func saveToken(_ token: String) { Keychain.set(token, for: id.tokenKey) }
    func logout() { Keychain.remove(id.tokenKey) }
}

enum TrackerStatusMapping {
    static func anilist(_ status: TrackerStatus) -> String {
        switch status {
        case .planning: return "PLANNING"
        case .reading: return "CURRENT"
        case .completed: return "COMPLETED"
        case .paused: return "PAUSED"
        case .dropped: return "DROPPED"
        case .repeating: return "REPEATING"
        }
    }

    static func mal(_ status: TrackerStatus) -> String {
        switch status {
        case .planning: return "plan_to_read"
        case .reading: return "reading"
        case .completed: return "completed"
        case .paused: return "on_hold"
        case .dropped: return "dropped"
        case .repeating: return "rereading"
        }
    }

    static func bangumi(_ status: TrackerStatus) -> Int {
        switch status {
        case .planning: return 1
        case .completed: return 2
        case .reading, .repeating: return 3
        case .paused: return 4
        case .dropped: return 5
        }
    }

    static func shikimori(_ status: TrackerStatus) -> String {
        switch status {
        case .planning: return "planned"
        case .reading: return "watching"
        case .completed: return "completed"
        case .paused: return "on_hold"
        case .dropped: return "dropped"
        case .repeating: return "rewatching"
        }
    }
}
