import Foundation

/// Downloads or opens a file, then routes it to Local Files or the backup importer.
/// Completions always run on the main queue.
enum FileImportManager {
    private static func finish<T>(_ completion: @escaping (Result<T, Error>) -> Void,
                                  _ result: Result<T, Error>) {
        DispatchQueue.main.async { completion(result) }
    }

    static func importFromURL(_ rawURL: String,
                              completion: @escaping (Result<String, Error>) -> Void) {
        let trimmed = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            finish(completion, .failure(SourceError.parsing("Enter a full http(s) URL.")))
            return
        }
        let fileName = url.lastPathComponent.isEmpty
            ? "download-\(Int(Date().timeIntervalSince1970))"
            : url.lastPathComponent
        let destination = FileStore.incomingDirectory.appendingPathComponent(fileName)
        HTTPClient.shared.download(url, to: destination) { result in
            switch result {
            case .failure(let error):
                finish(completion, .failure(error))
            case .success(let fileURL):
                importLocalFile(at: fileURL, completion: completion)
            }
        }
    }

    static func importLocalFile(at url: URL,
                                completion: @escaping (Result<String, Error>) -> Void) {
        let ext = url.pathExtension.lowercased()
        switch ext {
        case "cbz", "epub":
            DispatchQueue.global(qos: .userInitiated).async {
                if LocalFileSource.importFile(from: url) {
                    DispatchQueue.main.async {
                        NotificationCenter.default.post(name: .aidokuDataChanged, object: nil)
                        completion(.success("Imported \(url.lastPathComponent) into Local Files."))
                    }
                } else {
                    finish(completion, .failure(SourceError.parsing("Could not copy the file into Local Files.")))
                }
            }
        case "aib", "json":
            AidokuBackup.importBackup(from: url) { result in
                switch result {
                case .success(let summary): completion(.success(summary.message))
                case .failure(let error): completion(.failure(error))
                }
            }
        default:
            finish(completion, .failure(SourceError.parsing("Unsupported file type .\(ext). Use CBZ, EPUB, AIB or JSON.")))
        }
    }
}
