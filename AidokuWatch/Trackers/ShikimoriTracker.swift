import Foundation

/// Shikimori tracker (https://shikimori.one/api).
final class ShikimoriTracker: TrackerService {
    let id = TrackerID.shikimori
    private let base = URL(string: "https://shikimori.one")!
    private var cachedUserID: Int?

    func search(title: String, completion: @escaping (Result<[TrackerSearchResult], Error>) -> Void) {
        var components = URLComponents(url: base.appendingPathComponent("api/mangas"),
                                       resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "search", value: title),
                                 URLQueryItem(name: "limit", value: "12")]
        guard let url = components.url else {
            TrackerHTTP.main(.failure(TrackerError.parsing("Could not build the search URL.")), completion)
            return
        }
        let request = TrackerHTTP.request(url: url, headers: [:])
        TrackerHTTP.send(request) { result in
            TrackerHTTP.array(from: result) { parsed in
                switch parsed {
                case .failure(let error):
                    TrackerHTTP.main(.failure(error), completion)
                case .success(let array):
                    let results: [TrackerSearchResult] = array.compactMap { item in
                        guard let remoteID = item["id"] as? Int else { return nil }
                        let name = item["name"] as? String ?? "Untitled"
                        let russian = item["russian"] as? String
                        let image = (item["image"] as? [String: Any])?["original"] as? String
                        let coverURL = image.flatMap {
                            URL(string: $0, relativeTo: self.base)?.absoluteURL
                        }
                        return TrackerSearchResult(id: String(remoteID), title: name,
                                                   subtitle: (russian?.isEmpty ?? true) ? nil : russian,
                                                   coverURL: coverURL)
                    }
                    TrackerHTTP.main(.success(results), completion)
                }
            }
        }
    }

    func update(record: TrackRecord, completion: @escaping (Result<Void, Error>) -> Void) {
        guard let token = token else {
            TrackerHTTP.main(.failure(TrackerError.notLoggedIn), completion)
            return
        }
        guard let remoteID = record.remoteID, let mangaID = Int(remoteID) else {
            TrackerHTTP.main(.failure(TrackerError.remote("Link a manga to Shikimori first.")), completion)
            return
        }
        currentUserID(token: token) { userResult in
            switch userResult {
            case .failure(let error):
                TrackerHTTP.main(.failure(error), completion)
            case .success(let userID):
                self.existingRateID(token: token, userID: userID, mangaID: mangaID) { rateResult in
                    switch rateResult {
                    case .failure(let error):
                        TrackerHTTP.main(.failure(error), completion)
                    case .success(let rateID):
                        self.submitRate(token: token, rateID: rateID, userID: userID,
                                        mangaID: mangaID, record: record, completion: completion)
                    }
                }
            }
        }
    }

    // MARK: - Steps

    private func currentUserID(token: String, completion: @escaping (Result<Int, Error>) -> Void) {
        if let cached = cachedUserID {
            completion(.success(cached))
            return
        }
        let url = base.appendingPathComponent("api/users/whoami")
        let request = TrackerHTTP.request(url: url, headers: ["Authorization": "Bearer \(token)"])
        TrackerHTTP.send(request) { result in
            switch result {
            case .failure(let error):
                completion(.failure(error))
            case .success(let data, let response):
                let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
                guard (200..<300).contains(response.statusCode),
                      let userID = json["id"] as? Int else {
                    completion(.failure(TrackerError.remote("Shikimori login failed (HTTP \(response.statusCode)).")))
                    return
                }
                self.cachedUserID = userID
                completion(.success(userID))
            }
        }
    }

    private func existingRateID(token: String, userID: Int, mangaID: Int,
                                completion: @escaping (Result<Int?, Error>) -> Void) {
        var components = URLComponents(url: base.appendingPathComponent("api/v2/user_rates"),
                                       resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "user_id", value: String(userID)),
                                 URLQueryItem(name: "target_id", value: String(mangaID)),
                                 URLQueryItem(name: "target_type", value: "Manga")]
        guard let url = components.url else {
            completion(.failure(TrackerError.parsing("Could not build the rate URL.")))
            return
        }
        let request = TrackerHTTP.request(url: url, headers: ["Authorization": "Bearer \(token)"])
        TrackerHTTP.send(request) { result in
            TrackerHTTP.array(from: result) { parsed in
                switch parsed {
                case .failure(let error):
                    completion(.failure(error))
                case .success(let array):
                    let rateID = array.first?["id"] as? Int
                    completion(.success(rateID))
                }
            }
        }
    }

    private func submitRate(token: String, rateID: Int?, userID: Int, mangaID: Int,
                            record: TrackRecord,
                            completion: @escaping (Result<Void, Error>) -> Void) {
        var pairs: [(String, String)] = [
            ("user_rate[status]", TrackerStatusMapping.shikimori(record.status)),
            ("user_rate[chapters]", String(Int(record.lastChapterRead)))
        ]
        let url: URL
        let method: String
        if let rateID = rateID {
            url = base.appendingPathComponent("api/v2/user_rates/\(rateID)")
            method = "PATCH"
        } else {
            pairs.append(("user_rate[user_id]", String(userID)))
            pairs.append(("user_rate[target_id]", String(mangaID)))
            pairs.append(("user_rate[target_type]", "Manga"))
            url = base.appendingPathComponent("api/v2/user_rates")
            method = "POST"
        }
        let headers = ["Authorization": "Bearer \(token)",
                       "Content-Type": "application/x-www-form-urlencoded"]
        let request = TrackerHTTP.request(url: url, method: method, headers: headers,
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
