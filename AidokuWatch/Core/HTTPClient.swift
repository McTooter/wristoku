import Foundation

/// Small URLSession wrapper used by remote sources and the tracker clients.
/// No third-party networking, no background sessions (not available on watchOS).
final class HTTPClient {
    static let shared = HTTPClient()

    struct Response {
        let data: Data
        let response: HTTPURLResponse

        var text: String { String(data: data, encoding: .utf8) ?? "" }

        func json() -> Any? {
            try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
        }

        func jsonObject() -> [String: Any]? {
            json() as? [String: Any]
        }
    }

    private let session: URLSession

    init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 25
        configuration.timeoutIntervalForResource = 90
        configuration.httpMaximumConnectionsPerHost = 2
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.httpShouldSetCookies = true
        session = URLSession(configuration: configuration)
    }

    static let userAgent = "AidokuWatch/1.0 (Apple Watch; watchOS)"

    @discardableResult
    func get(_ url: URL, headers: [String: String] = [:],
             completion: @escaping (Result<Response, Error>) -> Void) -> URLSessionDataTask {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        for (key, value) in headers {
            request.setValue(value, forHTTPHeaderField: key)
        }
        let task = session.dataTask(with: request) { data, response, error in
            if let error = error {
                completion(.failure(SourceError.network(error.localizedDescription)))
                return
            }
            guard let http = response as? HTTPURLResponse else {
                completion(.failure(SourceError.network("No server response.")))
                return
            }
            guard (200..<300).contains(http.statusCode) else {
                let message: String
                switch http.statusCode {
                case 401, 403: message = "Server rejected the credentials (HTTP \(http.statusCode))."
                case 404: message = "Not found on the server (HTTP 404)."
                case 500...599: message = "Server error (HTTP \(http.statusCode)). Try again later."
                default: message = "Unexpected server response (HTTP \(http.statusCode))."
                }
                completion(.failure(SourceError.network(message)))
                return
            }
            completion(.success(Response(data: data ?? Data(), response: http)))
        }
        task.resume()
        return task
    }

    @discardableResult
    func post(_ url: URL, headers: [String: String] = [:], body: Data,
              completion: @escaping (Result<Response, Error>) -> Void) -> URLSessionDataTask {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpBody = body
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        for (key, value) in headers {
            request.setValue(value, forHTTPHeaderField: key)
        }
        let task = session.dataTask(with: request) { data, response, error in
            if let error = error {
                completion(.failure(SourceError.network(error.localizedDescription)))
                return
            }
            guard let http = response as? HTTPURLResponse else {
                completion(.failure(SourceError.network("No server response.")))
                return
            }
            guard (200..<300).contains(http.statusCode) else {
                completion(.failure(SourceError.network("HTTP \(http.statusCode) from \(url.host ?? "server").")))
                return
            }
            completion(.success(Response(data: data ?? Data(), response: http)))
        }
        task.resume()
        return task
    }

    static func basicAuth(username: String, password: String) -> String {
        let raw = "\(username):\(password)"
        let encoded = Data(raw.utf8).base64EncodedString()
        return "Basic \(encoded)"
    }

    /// Raw request escape hatch for APIs that need custom verbs, form bodies or
    /// non-2xx error payloads (trackers).
    func raw(_ request: URLRequest,
             completion: @escaping (Data?, HTTPURLResponse?, Error?) -> Void) {
        session.dataTask(with: request) { data, response, error in
            completion(data, response as? HTTPURLResponse, error)
        }.resume()
    }

    /// Streams a file to disk (used for imports of CBZ/EPUB/backup files).
    @discardableResult
    func download(_ url: URL, headers: [String: String] = [:], to destination: URL,
                  completion: @escaping (Result<URL, Error>) -> Void) -> URLSessionDownloadTask {
        var request = URLRequest(url: url)
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        for (key, value) in headers {
            request.setValue(value, forHTTPHeaderField: key)
        }
        let task = session.downloadTask(with: request) { location, response, error in
            if let error = error {
                completion(.failure(SourceError.network(error.localizedDescription)))
                return
            }
            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                completion(.failure(SourceError.network("HTTP \(http.statusCode) while downloading.")))
                return
            }
            guard let location = location else {
                completion(.failure(SourceError.network("The download returned no file.")))
                return
            }
            do {
                let directory = destination.deletingLastPathComponent()
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                if FileManager.default.fileExists(atPath: destination.path) {
                    try FileManager.default.removeItem(at: destination)
                }
                try FileManager.default.moveItem(at: location, to: destination)
                completion(.success(destination))
            } catch {
                completion(.failure(error))
            }
        }
        task.resume()
        return task
    }
}
