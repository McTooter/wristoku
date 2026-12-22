import Foundation
import Combine
import WatchConnectivity

/// Watch side of the Aidoku sync protocol.
///
/// Conflict rule: every record carries `updatedAt`, and incoming data is only
/// applied when it is strictly newer than local data. Reading progress can
/// therefore never be rolled back by an old snapshot.
final class SyncManager: NSObject, ObservableObject {
    static let shared = SyncManager()

    @Published private(set) var isSupported = false
    @Published private(set) var statusText = "iPhone sync not started"
    @Published private(set) var lastReceived: Date?
    @Published private(set) var lastSent: Date?
    @Published private(set) var pendingCount = 0

    private var session: WCSession?
    private var pendingManga: [String: SyncMangaProgress] = [:]
    private var pendingChapters: [String: SyncChapterProgress] = [:]
    private var sendWorkItem: DispatchWorkItem?
    private var outbox: [SyncEnvelope] = []

    private override init() {
        super.init()
    }

    func start() {
        guard WCSession.isSupported() else {
            isSupported = false
            statusText = "iPhone sync is not available on this device"
            return
        }
        isSupported = true
        let session = WCSession.default
        session.delegate = self
        session.activate()
        self.session = session
        statusText = "Connecting to iPhone…"
    }

    // MARK: - Sending

    /// Called by the reader. Batched: only the newest progress per chapter is sent.
    func queueProgress(mangaID: String, chapterID: String, page: Int, totalPages: Int,
                       completed: Bool, updatedAt: Date) {
        guard SettingsManager.shared.settings.syncEnabled else { return }
        pendingChapters[chapterID] = SyncChapterProgress(chapterID: chapterID, mangaID: mangaID,
                                                         page: page, totalPages: totalPages,
                                                         completed: completed, updatedAt: updatedAt)
        pendingManga[mangaID] = SyncMangaProgress(mangaID: mangaID, lastChapterID: chapterID,
                                                  lastPage: page, totalPages: totalPages,
                                                  updatedAt: updatedAt)
        pendingCount = pendingChapters.count
        sendWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.flushProgress() }
        sendWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: work)
    }

    private func flushProgress() {
        guard !pendingChapters.isEmpty else { return }
        let envelope = SyncEnvelope(
            mangaProgress: Array(pendingManga.values),
            chapterProgress: Array(pendingChapters.values)
        )
        pendingManga.removeAll()
        pendingChapters.removeAll()
        pendingCount = 0
        sendContext(envelope)
    }

    /// Sends everything the phone might need (used by the Sync screen).
    func sendFullSnapshot() {
        var envelope = SyncEnvelope()
        envelope.mangaProgress = MangaRepository.shared.allMangaProgress().map {
            SyncMangaProgress(mangaID: $0.mangaID, lastChapterID: $0.lastChapterID,
                              lastPage: $0.lastPage, totalPages: $0.totalPages, updatedAt: $0.updatedAt)
        }
        envelope.chapterProgress = MangaRepository.shared.allChapterProgress().map {
            SyncChapterProgress(chapterID: $0.chapterID, mangaID: $0.mangaID, page: $0.page,
                                totalPages: $0.totalPages, completed: $0.completed, updatedAt: $0.updatedAt)
        }
        let memberships = CategoryManager.shared.memberships()
        envelope.library = MangaRepository.shared.librarySnapshot().map {
            SyncLibraryEntry(mangaID: $0.mangaID, dateAdded: $0.dateAdded, favorite: $0.favorite,
                             categories: memberships[$0.mangaID]?.map { $0.id } ?? [])
        }
        envelope.history = ReadingHistoryManager.shared.entries(limit: 500).map {
            SyncHistory(mangaID: $0.mangaID, chapterID: $0.chapterID, page: $0.page,
                        totalPages: $0.totalPages, date: $0.date)
        }
        envelope.tracks = TrackerManager.shared.allTracks().map {
            SyncTrack(mangaID: $0.mangaID, trackerID: $0.trackerID, remoteID: $0.remoteID,
                      remoteTitle: $0.remoteTitle, status: $0.status.rawValue,
                      lastChapterRead: $0.lastChapterRead, score: $0.score, updatedAt: $0.updatedAt)
        }
        if let data = try? JSONEncoder().encode(SettingsManager.shared.settings),
           let json = String(data: data, encoding: .utf8) {
            envelope.settings = SyncSettings(json: json, updatedAt: SettingsManager.shared.lastModified)
        }

        guard let session = session, session.activationState == .activated else {
            enqueueOutbox(envelope)
            statusText = "Queued until the iPhone connects"
            return
        }
        guard let data = envelope.encoded() else { return }
        _ = session.transferUserInfo([SyncEnvelope.payloadKey: data])
        lastSent = Date()
        statusText = "Snapshot sent to iPhone"
    }

    private func sendContext(_ envelope: SyncEnvelope) {
        guard let data = envelope.encoded() else { return }
        guard let session = session, session.activationState == .activated else {
            enqueueOutbox(envelope)
            statusText = "Will sync when iPhone connects"
            return
        }
        do {
            try session.updateApplicationContext([SyncEnvelope.payloadKey: data])
            lastSent = Date()
            statusText = "Synced with iPhone"
        } catch {
            enqueueOutbox(envelope)
            statusText = "Could not reach iPhone yet"
        }
    }

    private func enqueueOutbox(_ envelope: SyncEnvelope) {
        outbox.append(envelope)
        if outbox.count > 20 {
            outbox.removeFirst(outbox.count - 20)
        }
    }

    private func drainOutbox() {
        guard !outbox.isEmpty else { return }
        let queued = outbox
        outbox.removeAll()
        for envelope in queued {
            guard let data = envelope.encoded(),
                  let session = session, session.activationState == .activated else {
                outbox.append(envelope)
                continue
            }
            _ = session.transferUserInfo([SyncEnvelope.payloadKey: data])
            lastSent = Date()
        }
        statusText = outbox.isEmpty ? "Synced with iPhone" : "Waiting for iPhone"
    }

    /// Sends any batched progress immediately (called when the app backgrounds).
    func flushNow() {
        sendWorkItem?.cancel()
        sendWorkItem = nil
        flushProgress()
    }

    // MARK: - Receiving

    private func receive(_ payload: [String: Any]) {
        guard let data = payload[SyncEnvelope.payloadKey] as? Data,
              let envelope = SyncEnvelope.decode(data) else { return }
        merge(envelope)
    }

    private func receive(file url: URL) {
        let data = try? Data(contentsOf: url)
        defer { try? FileManager.default.removeItem(at: url) }
        guard let data = data else { return }
        if let envelope = SyncEnvelope.decode(data) {
            merge(envelope)
        } else {
            // A backup file (Aidoku .aib or our JSON export).
            AidokuBackup.importBackup(data: data) { result in
                DispatchQueue.main.async {
                    switch result {
                    case .success(let summary):
                        self.statusText = "Imported \(summary.manga) manga, \(summary.chapters) chapters"
                    case .failure(let error):
                        self.statusText = "Import failed: \(error.localizedDescription)"
                    }
                }
            }
        }
    }

    /// Applies an incoming envelope using newest-wins per record.
    func merge(_ envelope: SyncEnvelope) {
        let repository = MangaRepository.shared
        var changed = false

        for progress in envelope.mangaProgress ?? [] {
            if let chapterID = progress.lastChapterID {
                let existingChapter = repository.chapterProgress(chapterID: chapterID)
                if existingChapter == nil || (existingChapter?.updatedAt ?? .distantPast) < progress.updatedAt {
                    repository.saveProgress(mangaID: progress.mangaID, chapterID: chapterID,
                                            page: progress.lastPage, totalPages: progress.totalPages,
                                            completed: false, updatedAt: progress.updatedAt)
                    changed = true
                }
            }
        }

        for progress in envelope.chapterProgress ?? [] {
            if let existing = repository.chapterProgress(chapterID: progress.chapterID),
               existing.updatedAt >= progress.updatedAt {
                continue
            }
            repository.saveProgress(mangaID: progress.mangaID, chapterID: progress.chapterID,
                                    page: progress.page, totalPages: progress.totalPages,
                                    completed: progress.completed, updatedAt: progress.updatedAt)
            changed = true
        }

        for entry in envelope.library ?? [] {
            guard repository.manga(id: entry.mangaID) != nil else { continue }
            repository.addToLibrary(mangaID: entry.mangaID, date: entry.dateAdded)
            repository.setFavorite(mangaID: entry.mangaID, favorite: entry.favorite)
            let existing = Set(CategoryManager.shared.categories(for: entry.mangaID).map { $0.id })
            let merged = existing.union(entry.categories)
            if merged != existing {
                CategoryManager.shared.setCategories(merged, for: entry.mangaID)
            }
            changed = true
        }

        for history in envelope.history ?? [] {
            ReadingHistoryManager.shared.applySynced(mangaID: history.mangaID,
                                                     chapterID: history.chapterID,
                                                     page: history.page,
                                                     totalPages: history.totalPages,
                                                     date: history.date)
            changed = true
        }

        for track in envelope.tracks ?? [] {
            let record = TrackRecord(mangaID: track.mangaID, trackerID: track.trackerID,
                                     remoteID: track.remoteID, remoteTitle: track.remoteTitle,
                                     status: TrackerStatus(rawValue: track.status) ?? .planning,
                                     lastChapterRead: track.lastChapterRead, score: track.score,
                                     updatedAt: track.updatedAt)
            let existing = TrackerManager.shared.record(mangaID: track.mangaID,
                                                        trackerID: TrackerID(rawValue: track.trackerID) ?? .aniList)
            if existing == nil || (existing?.updatedAt ?? .distantPast) < track.updatedAt {
                TrackerManager.shared.save(record)
                changed = true
            }
        }

        if let settings = envelope.settings,
           settings.updatedAt > SettingsManager.shared.lastModified,
           let data = settings.json.data(using: .utf8),
           let decoded = try? JSONDecoder().decode(AppSettings.self, from: data) {
            DispatchQueue.main.async {
                SettingsManager.shared.replace(with: decoded, updatedAt: settings.updatedAt)
            }
            changed = true
        }

        DispatchQueue.main.async {
            self.lastReceived = Date()
            self.statusText = "Received data from iPhone"
            if changed {
                NotificationCenter.default.post(name: .aidokuDataChanged, object: nil)
            }
        }
    }
}

// MARK: - WCSessionDelegate

extension SyncManager: WCSessionDelegate {
    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState,
                 error: Error?) {
        DispatchQueue.main.async {
            switch activationState {
            case .activated:
                self.statusText = session.isCompanionAppInstalled
                    ? "Connected to iPhone"
                    : "No companion app on iPhone"
                self.drainOutbox()
            case .inactive:
                self.statusText = "iPhone session inactive"
            case .notActivated:
                self.statusText = error.map { "iPhone sync error: \($0.localizedDescription)" }
                    ?? "iPhone sync not activated"
            @unknown default:
                self.statusText = "iPhone sync unknown state"
            }
        }
    }

    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        receive(applicationContext)
    }

    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        receive(userInfo)
    }

    func session(_ session: WCSession, didReceive file: WCSessionFile) {
        receive(file: file.fileURL)
    }

    func sessionReachabilityDidChange(_ session: WCSession) {
        DispatchQueue.main.async {
            self.statusText = session.isReachable ? "iPhone reachable" : "iPhone not reachable"
        }
    }
}
