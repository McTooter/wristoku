import Foundation

/// Bangumi.tv tracker (https://api.bgm.tv, API v0).
final class BangumiTracker: TrackerService {
    let id = TrackerID.bangumi
    private let base = URL(string: "https://api.bgm.tv")!

    func search(title: String, completion: @escaping (Result<[TrackerSearchResult], Error>) -> Void) {
        guard let token = token else {
            TrackerHTTP.main(.failure(TrackerError.notLoggedIn), completion)
            return
        }
        let url = base.appendingPathComponent("v0/search/subjects")
        // Subject type 1 = book (manga lives there on Bangumi).
        let body = TrackerHTTP.json(["keyword": title, "filter": ["type": [1]]])
        let headers = ["Authorization": "Bearer \(token)",
                       "Content-Type": "application/json",
                       "Accept": "application/json"]
        let request = TrackerHTTP.request(url: url, method: "POST", headers: headers, body: body)
        TrackerHTTP.send(request) { result in
            switch result {
            case .failure(let error):
                TrackerHTTP.main(.failure(error), completion)
            case .success(let data, let response):
                let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
                guard (200..<300).contains(response.statusCode) else {
                    let message = (json["message"] as? String)
                        ?? (json["title"] as? String) ?? "HTTP \(response.statusCode)"
                    TrackerHTTP.main(.failure(TrackerError.remote(message)), completion)
                    return
                }
                let entries = json["data"] as? [[String: Any]] ?? []
                let results: [TrackerSearchResult] = entries.compactMap { entry in
                    guard let remoteID = entry["id"] as? Int else { return nil }
                    let name = entry["name"] as? String ?? "Untitled"
                    let chinese = entry["name_cn"] as? String
                    let images = entry["images"] as? [String: Any] ?? [:]
                    let cover = (images["common"] as? String) ?? (images["medium"] as? String)
                        ?? (images["large"] as? String)
                    return TrackerSearchResult(id: String(remoteID), title: name,
                                               subtitle: (chinese?.isEmpty ?? true) ? nil : chinese,
                                               coverURL: cover.flatMap(URL.init(string:)))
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
            TrackerHTTP.main(.failure(TrackerError.remote("Link a manga to Bangumi first.")), completion)
            return
        }
        let url = base.appendingPathComponent("v0/users/-/collections/\(remoteID)")
        var payload: [String: Any] = ["type": TrackerStatusMapping.bangumi(record.status)]
        if record.lastChapterRead > 0 {
            payload["ep_status"] = Int(record.lastChapterRead)
        }
        guard let body = TrackerHTTP.json(payload) else {
            TrackerHTTP.main(.failure(TrackerError.parsing("Could not encode the request.")), completion)
            return
        }
        let headers = ["Authorization": "Bearer \(token)",
                       "Content-Type": "application/json",
                       "Accept": "application/json"]

        // POST creates the collection; PATCH updates it if it already exists.
        let create = TrackerHTTP.request(url: url, method: "POST", headers: headers, body: body)
        TrackerHTTP.send(create) { result in
            switch result {
            case .success(_, let response) where (200..<300).contains(response.statusCode):
                TrackerHTTP.main(.success(()), completion)
            default:
                let update = TrackerHTTP.request(url: url, method: "PATCH", headers: headers, body: body)
                TrackerHTTP.send(update) { secondResult in
                    switch secondResult {
                    case .failure(let error):
                        TrackerHTTP.main(.failure(error), completion)
                    case .success(let data, let response):
                        if (200..<300).contains(response.statusCode) {
                            TrackerHTTP.main(.success(()), completion)
                        } else {
                            let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
                            let message = (json["message"] as? String)
                                ?? (json["title"] as? String) ?? "HTTP \(response.statusCode)"
                            TrackerHTTP.main(.failure(TrackerError.remote(message)), completion)
                        }
                    }
                }
            }
        }
    }
}
