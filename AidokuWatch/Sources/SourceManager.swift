import Foundation
import Combine

enum SourceType: String, CaseIterable {
    case local, komga, kavita, suwayomi, opds

    var label: String {
        switch self {
        case .local: return "Local Files"
        case .komga: return "Komga"
        case .kavita: return "Kavita"
        case .suwayomi: return "Suwayomi"
        case .opds: return "OPDS Catalog"
        }
    }

    var iconSystemName: String {
        switch self {
        case .local: return "folder"
        case .komga: return "server.rack"
        case .kavita: return "books.vertical"
        case .suwayomi: return "arrow.triangle.2.circlepath"
        case .opds: return "list.bullet.rectangle"
        }
    }

    var needsServerURL: Bool { self != .local }
    var needsCredentials: Bool { self != .local }
    var helpText: String {
        switch self {
        case .local:
            return "Read CBZ and EPUB files placed in the app's Local Library folder (via sync or a download URL)."
        case .komga:
            return "Connect to a Komga server. Enter the server URL, email and password (or an API key as password)."
        case .kavita:
            return "Connect to a Kavita server. Enter the server URL and an API key."
        case .suwayomi:
            return "Connect to a Suwayomi/Tachidesk server. Enter the server URL; credentials are optional."
        case .opds:
            return "Connect to an OPDS catalog (Calibre content server, Komga /opds, Kavita, COPS...). Enter the catalog URL; basic-auth credentials are optional."
        }
    }
}

/// Owns configured sources and instantiates their adapters.
final class SourceManager: ObservableObject {
    static let shared = SourceManager()

    @Published private(set) var sources: [SourceRecord] = []

    private let db = WatchDatabase.shared
    private var cache: [String: MangaSource] = [:]

    private init() {}

    func refresh() {
        let records: [SourceRecord] = (try? db.perform { connection -> [SourceRecord] in
            let statement = try DatabaseStatement(database: connection, sql: """
            SELECT key, type, name, base_url, username, language, enabled, sort_key
            FROM sources ORDER BY sort_key, name COLLATE NOCASE;
            """)
            var records: [SourceRecord] = []
            while try statement.step() {
                records.append(SourceRecord(
                    key: statement.requiredText(0),
                    type: statement.requiredText(1),
                    name: statement.requiredText(2),
                    baseURL: statement.text(3),
                    username: statement.text(4),
                    language: statement.text(5) ?? "en",
                    enabled: statement.bool(6),
                    sortKey: statement.int(7)
                ))
            }
            return records
        }) ?? []
        sources = records
        cache = cache.filter { key, _ in records.contains { $0.key == key } }
    }

    var enabledSources: [SourceRecord] { sources.filter { $0.enabled } }

    func record(for key: String) -> SourceRecord? {
        sources.first { $0.key == key }
    }

    @discardableResult
    func addSource(type: SourceType, name: String, baseURL: String?,
                   username: String?, password: String?) -> SourceRecord? {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { return nil }
        // The local source keeps a stable key so library entries survive relaunches.
        let key = type == .local ? "local"
            : type.rawValue + "-" + UUID().uuidString.prefix(8).lowercased()
        let sortKey = (sources.map { $0.sortKey }.max() ?? -1) + 1
        let record = SourceRecord(key: key, type: type.rawValue, name: trimmedName,
                                  baseURL: baseURL?.trimmingCharacters(in: .whitespacesAndNewlines),
                                  username: username, language: "en", enabled: true, sortKey: sortKey)
        do {
            try db.execute("""
            INSERT INTO sources (key, type, name, base_url, username, language, enabled, sort_key)
            VALUES (?,?,?,?,?,?,?,?);
            """) {
                $0.bind(1, record.key)
                $0.bind(2, record.type)
                $0.bind(3, record.name)
                $0.bind(4, record.baseURL)
                $0.bind(5, record.username)
                $0.bind(6, record.language)
                $0.bind(7, record.enabled)
                $0.bind(8, record.sortKey)
            }
            if let password = password, !password.isEmpty {
                Keychain.set(password, for: "source.\(key).password")
            }
            refresh()
            return record
        } catch {
            Log.error("add source failed: \(error.localizedDescription)")
            return nil
        }
    }

    func updateSource(_ record: SourceRecord, password: String?) {
        try? db.execute("""
        UPDATE sources SET name = ?, base_url = ?, username = ?, enabled = ? WHERE key = ?;
        """) {
            $0.bind(1, record.name)
            $0.bind(2, record.baseURL)
            $0.bind(3, record.username)
            $0.bind(4, record.enabled)
            $0.bind(5, record.key)
        }
        if let password = password, !password.isEmpty {
            Keychain.set(password, for: "source.\(record.key).password")
        }
        cache.removeValue(forKey: record.key)
        refresh()
    }

    func removeSource(key: String) {
        try? db.execute("DELETE FROM sources WHERE key = ?;") { $0.bind(1, key) }
        Keychain.remove("source.\(key).password")
        cache.removeValue(forKey: key)
        refresh()
    }

    func password(for key: String) -> String? {
        Keychain.get("source.\(key).password")
    }

    /// Adapter for a configured source, or nil when the source is unknown.
    func source(for key: String) -> MangaSource? {
        if let cached = cache[key] { return cached }
        guard let record = record(for: key),
              let type = SourceType(rawValue: record.type) else { return nil }
        let adapter: MangaSource?
        switch type {
        case .local:
            adapter = LocalFileSource(key: record.key)
        case .komga:
            adapter = KomgaSource(record: record, password: password(for: key))
        case .kavita:
            adapter = KavitaSource(record: record, password: password(for: key))
        case .suwayomi:
            adapter = SuwayomiSource(record: record, password: password(for: key))
        case .opds:
            adapter = OPDSSource(record: record, password: password(for: key))
        }
        if let adapter = adapter { cache[key] = adapter }
        return adapter
    }

    func ensureLocalSource() {
        if !sources.contains(where: { $0.type == SourceType.local.rawValue }) {
            _ = addSource(type: .local, name: "Local Files", baseURL: nil, username: nil, password: nil)
        }
    }
}
