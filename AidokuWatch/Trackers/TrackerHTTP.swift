import Foundation

/// Shared request plumbing for the tracker clients.
enum TrackerHTTP {
    static func request(url: URL, method: String = "GET", headers: [String: String],
                        body: Data? = nil) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.httpBody = body
        request.setValue(HTTPClient.userAgent, forHTTPHeaderField: "User-Agent")
        for (key, value) in headers {
            request.setValue(value, forHTTPHeaderField: key)
        }
        return request
    }

    static func json(_ object: Any) -> Data? {
        try? JSONSerialization.data(withJSONObject: object, options: [])
    }

    /// RFC 3986 unreserved characters are the only safe form-encoded set:
    /// `.urlQueryAllowed` keeps `&`, `=` and `+`, which would split a value
    /// into extra form fields.
    private static let formAllowed: CharacterSet = {
        var set = CharacterSet.alphanumerics
        set.insert(charactersIn: "-._~")
        return set
    }()

    static func form(_ pairs: [(String, String)]) -> Data {
        let string = pairs.map { key, value in
            let escapedKey = key.addingPercentEncoding(withAllowedCharacters: formAllowed) ?? key
            let escapedValue = value.addingPercentEncoding(withAllowedCharacters: formAllowed) ?? value
            return escapedKey + "=" + escapedValue
        }.joined(separator: "&")
        return Data(string.utf8)
    }

    static func send(_ request: URLRequest,
                     completion: @escaping (Result<(Data, HTTPURLResponse), Error>) -> Void) {
        HTTPClient.shared.raw(request) { data, response, error in
            if let error = error {
                completion(.failure(TrackerError.network(error.localizedDescription)))
                return
            }
            guard let http = response else {
                completion(.failure(TrackerError.network("No response.")))
                return
            }
            completion(.success((data ?? Data(), http)))
        }
    }

    /// Turns a successful response into a JSON object, and a failing one into
    /// a readable remote error.
    static func object(from result: Result<(Data, HTTPURLResponse), Error>,
                       completion: @escaping (Result<[String: Any], Error>) -> Void) {
        switch result {
        case .failure(let error):
            completion(.failure(error))
        case .success(let data, let response):
            let json = (try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]))
            if (200..<300).contains(response.statusCode) {
                if let object = json as? [String: Any] {
                    completion(.success(object))
                } else {
                    completion(.success([:]))
                }
            } else {
                let message = (json as? [String: Any])?["message"] as? String
                    ?? (json as? [String: Any])?["error"] as? String
                    ?? String(data: data, encoding: .utf8)?.prefix(140).description
                    ?? "HTTP \(response.statusCode)"
                completion(.failure(TrackerError.remote("\(message) (HTTP \(response.statusCode))")))
            }
        }
    }

    static func array(from result: Result<(Data, HTTPURLResponse), Error>,
                      completion: @escaping (Result<[[String: Any]], Error>) -> Void) {
        switch result {
        case .failure(let error):
            completion(.failure(error))
        case .success(let data, let response):
            let json = (try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]))
            if (200..<300).contains(response.statusCode), let array = json as? [[String: Any]] {
                completion(.success(array))
            } else if let object = json as? [String: Any] {
                let message = (object["message"] as? String) ?? (object["error"] as? String)
                    ?? "HTTP \(response.statusCode)"
                completion(.failure(TrackerError.remote(message)))
            } else {
                completion(.failure(TrackerError.parsing("Expected a JSON list.")))
            }
        }
    }

    static func main<T>(_ result: Result<T, Error>, _ completion: @escaping (Result<T, Error>) -> Void) {
        DispatchQueue.main.async { completion(result) }
    }

    static func query(_ string: String) -> String {
        string.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? string
    }
}
