import SwiftUI

/// Per-manga tracker links for the four supported services.
struct MangaTrackingView: View {
    let manga: Manga
    @ObservedObject private var trackerManager = TrackerManager.shared
    @Environment(\.presentationMode) private var presentationMode
    @State private var loginTracker: TrackerID?
    @State private var searchTracker: TrackerID?
    @State private var recordSheet: TrackRecord?

    var body: some View {
        List {
            ForEach(TrackerID.allCases, id: \.self) { tracker in
                let record = trackerManager.record(mangaID: manga.id, trackerID: tracker)
                Button {
                    Haptics.play(.tap)
                    if !trackerManager.isLoggedIn(tracker) {
                        loginTracker = tracker
                    } else if let record = record {
                        recordSheet = record
                    } else {
                        searchTracker = tracker
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: tracker.iconSystemName).font(.footnote)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(tracker.name).font(.footnote)
                            Text(record?.remoteTitle
                                 ?? (trackerManager.isLoggedIn(tracker) ? "Not linked" : "Not logged in"))
                                .font(.system(size: 10))
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                        if let record = record {
                            Text(record.status.label).font(.system(size: 9)).foregroundColor(.secondary)
                        }
                    }
                }
            }
            if let message = trackerManager.lastSyncMessage {
                Text(message).font(.caption2).foregroundColor(.secondary)
            }
            Button("Done") {
                presentationMode.wrappedValue.dismiss()
            }
        }
        .sheet(item: $loginTracker) { tracker in
            TrackerLoginView(tracker: tracker)
        }
        .sheet(item: $searchTracker) { tracker in
            TrackerSearchView(manga: manga, tracker: tracker)
        }
        .sheet(item: $recordSheet) { record in
            TrackerRecordView(record: record)
        }
    }
}

extension TrackerID: Identifiable {
    var id: String { rawValue }
}

struct TrackerLoginView: View {
    let tracker: TrackerID
    @Environment(\.presentationMode) private var presentationMode
    @State private var token = ""

    var body: some View {
        List {
            Text(tracker.loginHelp).font(.caption2).foregroundColor(.secondary)
            TextField("Access token", text: $token)
            Button("Save Token") {
                TrackerManager.shared.service(for: tracker)?.saveToken(
                    token.trimmingCharacters(in: .whitespacesAndNewlines))
                presentationMode.wrappedValue.dismiss()
            }
            .disabled(token.trimmingCharacters(in: .whitespaces).isEmpty)
            if TrackerManager.shared.isLoggedIn(tracker) {
                Button("Log Out") {
                    TrackerManager.shared.service(for: tracker)?.logout()
                    presentationMode.wrappedValue.dismiss()
                }
            }
        }
        .onAppear { token = Keychain.get(tracker.tokenKey) ?? "" }
    }
}

struct TrackerSearchView: View {
    let manga: Manga
    let tracker: TrackerID
    @Environment(\.presentationMode) private var presentationMode
    @State private var query: String
    @State private var results: [TrackerSearchResult] = []
    @State private var isLoading = false
    @State private var error: String?

    init(manga: Manga, tracker: TrackerID) {
        self.manga = manga
        self.tracker = tracker
        _query = State(initialValue: manga.title)
    }

    var body: some View {
        List {
            HStack(spacing: 4) {
                TextField("Title", text: $query).font(.footnote)
                Button { search() } label: {
                    Image(systemName: "magnifyingglass").font(.footnote)
                }
                .buttonStyle(.plain)
            }
            if isLoading {
                HStack { Spacer(); ProgressView(); Spacer() }
            }
            if let error = error {
                Text(error).font(.caption2).foregroundColor(.red)
            }
            ForEach(results) { result in
                Button {
                    TrackerManager.shared.link(mangaID: manga.id, trackerID: tracker,
                                               result: result, chapterNumber: currentChapterNumber())
                    Haptics.play(.success)
                    presentationMode.wrappedValue.dismiss()
                } label: {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(result.title).font(.footnote).lineLimit(2)
                        if let subtitle = result.subtitle {
                            Text(subtitle).font(.system(size: 10)).foregroundColor(.secondary)
                        }
                    }
                }
            }
        }
        .onAppear { if results.isEmpty { search() } }
    }

    private func currentChapterNumber() -> Float {
        guard let progress = MangaRepository.shared.mangaProgress(mangaID: manga.id),
              let chapter = progress.lastChapterID.flatMap({ ChapterManager.shared.chapter(id: $0) }) else {
            return 0
        }
        return chapter.number ?? 0
    }

    private func search() {
        isLoading = true
        error = nil
        TrackerManager.shared.service(for: tracker)?.search(title: query) { result in
            isLoading = false
            switch result {
            case .success(let found): results = found
            case .failure(let failure): error = failure.localizedDescription
            }
        }
    }
}

struct TrackerRecordView: View {
    @State private var record: TrackRecord
    @Environment(\.presentationMode) private var presentationMode
    @State private var status: TrackerStatus
    @State private var progress: Int
    @State private var score: Int

    init(record: TrackRecord) {
        _record = State(initialValue: record)
        _status = State(initialValue: record.status)
        _progress = State(initialValue: Int(record.lastChapterRead))
        _score = State(initialValue: Int(record.score ?? 0))
    }

    var body: some View {
        List {
            Section(record.remoteTitle ?? "Linked manga") {
                Picker("Status", selection: $status) {
                    ForEach(TrackerStatus.allCases, id: \.self) { status in
                        Text(status.label).tag(status)
                    }
                }
                WatchStepper(title: "Progress \(progress)", value: $progress, range: 0...100_000)
                WatchStepper(title: "Score \(score)", value: $score, range: 0...100)
            }
            Button("Save & Sync") {
                record.status = status
                record.lastChapterRead = Float(progress)
                record.score = score > 0 ? Float(score) : nil
                record.updatedAt = Date()
                TrackerManager.shared.save(record)
                TrackerManager.shared.push(record)
                presentationMode.wrappedValue.dismiss()
            }
            Button("Unlink") {
                let trackerID = TrackerID(rawValue: record.trackerID) ?? .aniList
                TrackerManager.shared.delete(mangaID: record.mangaID, trackerID: trackerID)
                presentationMode.wrappedValue.dismiss()
            }
        }
    }
}
