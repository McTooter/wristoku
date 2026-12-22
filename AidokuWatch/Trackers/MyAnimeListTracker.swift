import Foundation

/// MyAnimeList v2 tracker (https://api.myanimelist.net/v2).
final class MyAnimeListTracker: TrackerService {
    let id = TrackerID.myAnimeList
    private let base = URL(string: "https://api.myanimelist.net/v2")!

    func search(title: String, completion: @escaping (Result<[TrackerSearchResult], Error>) -> Void) {
        guard let token = token else {
            TrackerHTTP.main(.failure(TrackerError.notLoggedIn), completion)
            return
        }
        var components = URLComponents(url: base.appendingPathComponent("manga"), resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "q", value: title),
            URLQueryItem(name: "limit", value: "12"),
            URLQueryItem(name: "fields", value: "title,main_picture,alternative_titles,num_chapters")
        ]
        guard let url = components.url else {
            TrackerHTTP.main(.failure(TrackerError.parsing("Could not build the search URL.")), completion)
            return
        }
        let request = TrackerHTTP.request(url: url, headers: ["Authorization": "Bearer \(token)"])
        TrackerHTTP.send(request) { result in
            switch result {
            case .failure(let error):
                TrackerHTTP.main(.failure(error), completion)
            case .success(let data, let response):
                let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
                guard (200..<300).contains(response.statusCode) else {
                    let message = (json["error"] as? String) ?? "HTTP \(response.statusCode)"
                    TrackerHTTP.main(.failure(TrackerError.remote(message)), completion)
                    return
                }
                let entries = json["data"] as? [[String: Any]] ?? []
                let results: [TrackerSearchResult] = entries.compactMap { entry in
                    guard let node = entry["node"] as? [String: Any],
                          let remoteID = node["id"] as? Int else { return nil }
                    let name = node["title"] as? String ?? "Untitled"
                    let picture = (node["main_picture"] as? [String: Any])?["medium"] as? String
                    let count = node["num_chapters"] as? Int
                    return TrackerSearchResult(id: String(remoteID), title: name,
                                               subtitle: count.map { "\($0) chapters" },
                                               coverURL: picture.flatMap(URL.init(string:)))
                }
                TrackerHTTP.main(.success(results), completion)
            }
        }
    }

    func update(record: TrackRecord, completion: @escaping (Result<Void, Error>) -> Void) {
        guard let token = token else {
            TrackerHTTP.main(.failure(TrackerError.notLoggedIn), completion)
            return
        }
        guard let remoteID = record.remoteID else {
            TrackerHTTP.main(.failure(TrackerError.remote("Link a manga to MyAnimeList first.")), completion)
            return
        }
        let url = base.appendingPathComponent("manga/\(remoteID)/my_list_status")
        var pairs: [(String, String)] = [
            ("status", TrackerStatusMapping.mal(record.status)),
            ("num_chapters_read", String(Int(record.lastChapterRead)))
        ]
        if let score = record.score {
            pairs.append(("score", String(Int(score))))
        }
        let headers = ["Authorization": "Bearer \(token)",
                       "Content-Type": "application/x-www-form-urlencoded"]
        let request = TrackerHTTP.request(url: url, method: "PATCH", headers: headers,
                                          body: TrackerHTTP.form(pairs))
        TrackerHTTP.send(request) { result in
            switch result {
            case .failure(let error):
                TrackerHTTP.main(.failure(error), completion)
            case .success(let data, let response):
                if (200..<300).contains(response.statusCode) {
                    TrackerHTTP.main(.success(()), completion)
                } else {
                    let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
                    let message = (json["error"] as? String)
                        ?? (json["message"] as? String) ?? "HTTP \(response.statusCode)"
                    TrackerHTTP.main(.failure(TrackerError.remote(message)), completion)
                }
            }
        }
    }
}
