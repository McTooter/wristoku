import Foundation

/// AniList GraphQL tracker (https://graphql.anilist.co).
final class AniListTracker: TrackerService {
    let id = TrackerID.aniList
    private let endpoint = URL(string: "https://graphql.anilist.co")!

    func search(title: String, completion: @escaping (Result<[TrackerSearchResult], Error>) -> Void) {
        guard let token = token else {
            TrackerHTTP.main(.failure(TrackerError.notLoggedIn), completion)
            return
        }
        let query = """
        query ($search: String) {
          Page(perPage: 12) {
            media(search: $search, type: MANGA) {
              id
              title { romaji english native }
              coverImage { medium }
              chapters
            }
          }
        }
        """
        graphQL(query: query, variables: ["search": title], token: token) { result in
            switch result {
            case .failure(let error):
                TrackerHTTP.main(.failure(error), completion)
            case .success(let data):
                let page = data["Page"] as? [String: Any]
                let media = page?["media"] as? [[String: Any]] ?? []
                let results: [TrackerSearchResult] = media.compactMap { item in
                    guard let mediaID = item["id"] as? Int else { return nil }
                    let titles = item["title"] as? [String: Any] ?? [:]
                    let name = (titles["english"] as? String)
                        ?? (titles["romaji"] as? String)
                        ?? (titles["native"] as? String) ?? "Untitled"
                    let chapters = item["chapters"] as? Int
                    let cover = (item["coverImage"] as? [String: Any])?["medium"] as? String
                    return TrackerSearchResult(id: String(mediaID), title: name,
                                               subtitle: chapters.map { "\($0) chapters" },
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
        guard let remoteID = record.remoteID, let mediaID = Int(remoteID) else {
            TrackerHTTP.main(.failure(TrackerError.remote("Link a manga to AniList first.")), completion)
            return
        }
        let mutation = """
        mutation ($id: Int, $status: MediaListStatus, $progress: Int, $score: Float) {
          SaveMediaListEntry(mediaId: $id, status: $status, progress: $progress, score: $score) {
            id status progress
          }
        }
        """
        var variables: [String: Any] = [
            "id": mediaID,
            "status": TrackerStatusMapping.anilist(record.status),
            "progress": Int(record.lastChapterRead)
        ]
        if let score = record.score { variables["score"] = Double(score) }
        graphQL(query: mutation, variables: variables, token: token) { result in
            TrackerHTTP.main(result.map { _ in () }, completion)
        }
    }

    private func graphQL(_ query: String, variables: [String: Any], token: String,
                         completion: @escaping (Result<[String: Any], Error>) -> Void) {
        guard let body = TrackerHTTP.json(["query": query, "variables": variables]) else {
            completion(.failure(TrackerError.parsing("Could not encode the request.")))
            return
        }
        let headers = ["Authorization": "Bearer \(token)",
                       "Content-Type": "application/json",
                       "Accept": "application/json"]
        let request = TrackerHTTP.request(url: endpoint, method: "POST", headers: headers, body: body)
        TrackerHTTP.send(request) { result in
            switch result {
            case .failure(let error):
                completion(.failure(error))
            case .success(let data, let response):
                let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
                if let errors = json["errors"] as? [[String: Any]],
                   let message = errors.first?["message"] as? String {
                    completion(.failure(TrackerError.remote(message)))
                    return
                }
                guard (200..<300).contains(response.statusCode) else {
                    completion(.failure(TrackerError.remote("AniList returned HTTP \(response.statusCode).")))
                    return
                }
                completion(.success(json["data"] as? [String: Any] ?? [:]))
            }
        }
    }
}
