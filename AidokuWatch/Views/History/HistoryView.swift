import SwiftUI

struct HistoryView: View {
    @State private var entries: [HistoryEntry] = []

    var body: some View {
        List {
            NavigationLink(destination: ReadingStatsView()) {
                Label("Reading Stats", systemImage: "chart.bar")
                    .font(.footnote)
            }

            if entries.isEmpty {
                Text("No reading history yet").font(.caption2).foregroundColor(.secondary)
            }

            ForEach(entries) { entry in
                row(entry)
            }
        }
        .onAppear { reload() }
        .onReceive(NotificationCenter.default.publisher(for: .aidokuDataChanged)) { _ in reload() }
    }

    @ViewBuilder private func row(_ entry: HistoryEntry) -> some View {
        let manga = MangaRepository.shared.manga(id: entry.mangaID)
        let chapter = ChapterManager.shared.chapter(id: entry.chapterID)
        if let manga = manga, let chapter = chapter {
            NavigationLink(destination: ReaderView(manga: manga, chapter: chapter)) {
                HStack(spacing: 5) {
                    CoverView(manga: manga, width: 26)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(manga.title).font(.footnote).lineLimit(1)
                        Text(chapter.displayTitle).font(.system(size: 10)).foregroundColor(.secondary).lineLimit(1)
                        Text("Page \(entry.page + 1) · \(Format.relativeDate(entry.date))")
                            .font(.system(size: 9)).foregroundColor(.secondary)
                    }
                    Spacer(minLength: 0)
                }
            }
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                Button {
                    ReadingHistoryManager.shared.delete(entryID: entry.id)
                    reload()
                } label: {
                    Label("Delete", systemImage: "trash")
                }
            }
        }
    }

    private func reload() {
        entries = ReadingHistoryManager.shared.entries(limit: 60)
    }
}

struct ReadingStatsView: View {
    @State private var stats = ReadingStatistics()

    var body: some View {
        List {
            row("Manga read", "\(stats.mangaRead)")
            row("Chapters read", "\(stats.chaptersRead)")
            row("Pages read", "\(stats.pagesRead)")
            row("Time read", Format.duration(stats.timeRead))
            row("Sessions", "\(stats.sessions)")
            Button("Clear History") {
                ReadingHistoryManager.shared.clear()
                stats = ReadingStatistics()
            }
        }
        .onAppear { stats = ReadingHistoryManager.shared.statistics() }
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).font(.footnote)
            Spacer()
            Text(value).font(.footnote.bold())
        }
    }
}
