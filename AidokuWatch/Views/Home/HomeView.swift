import SwiftUI

struct HomeView: View {
    @State private var continueItems: [(manga: Manga, progress: MangaProgress)] = []
    @State private var updates: [MangaUpdateRecord] = []
    @State private var recent: [HistoryEntry] = []
    @State private var isRefreshing = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                header

                if !continueItems.isEmpty {
                    SectionHeader(title: "Continue Reading")
                    ForEach(continueItems.indices, id: \.self) { index in
                        let item = continueItems[index]
                        continueRow(manga: item.manga, progress: item.progress)
                    }
                }

                if !updates.isEmpty {
                    SectionHeader(title: "Updates", action: {
                        UpdateManager.shared.markAllSeen()
                        reload()
                    })
                    ForEach(updates) { update in
                        updateRow(update)
                    }
                }

                if !recent.isEmpty {
                    SectionHeader(title: "Recently Read")
                    ForEach(recent.prefix(4)) { entry in
                        recentRow(entry)
                    }
                }

                if continueItems.isEmpty && updates.isEmpty && recent.isEmpty {
                    EmptyStateView(icon: "books.vertical", title: "Nothing here yet",
                                   message: "Add manga from Browse or import a backup in Settings.")
                        .frame(maxWidth: .infinity)
                }

                SectionHeader(title: "Shortcuts")
                HStack(spacing: 6) {
                    NavigationLink(destination: BrowseView()) {
                        shortcutLabel("safari", "Browse")
                    }
                    NavigationLink(destination: DownloadsView()) {
                        shortcutLabel("arrow.down.circle", "Downloads")
                    }
                    NavigationLink(destination: HistoryView()) {
                        shortcutLabel("clock", "History")
                    }
                    NavigationLink(destination: SettingsView()) {
                        shortcutLabel("gear", "Settings")
                    }
                }
            }
            .padding(.horizontal, 4)
        }
        .onAppear(perform: reload)
        .onReceive(NotificationCenter.default.publisher(for: .aidokuDataChanged)) { _ in
            reload()
        }
    }

    private var header: some View {
        HStack {
            Text("Aidoku").font(.headline)
            Spacer()
            if isRefreshing {
                ProgressView()
            } else {
                CircleIconButton(systemName: "arrow.clockwise", size: 26, action: refreshLibrary)
            }
        }
    }

    private func shortcutLabel(_ icon: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Image(systemName: icon).font(.footnote)
            Text(label).font(.system(size: 9))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.08)))
    }

    // MARK: - Rows

    @ViewBuilder private func continueRow(manga: Manga, progress: MangaProgress) -> some View {
        let chapter = progress.lastChapterID.flatMap { ChapterManager.shared.chapter(id: $0) }
        if let chapter = chapter {
            NavigationLink(destination: ReaderView(manga: manga, chapter: chapter)) {
                HStack(spacing: 6) {
                    CoverView(manga: manga, width: 30)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(manga.title).font(.footnote).lineLimit(1)
                        Text("\(chapter.displayTitle) · \(progress.lastPage + 1)/\(max(progress.totalPages, 1))")
                            .font(.system(size: 10)).foregroundColor(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "play.fill").font(.caption2)
                }
            }
        } else {
            NavigationLink(destination: MangaDetailView(manga: manga)) {
                MangaRow(manga: manga)
            }
        }
    }

    @ViewBuilder private func updateRow(_ update: MangaUpdateRecord) -> some View {
        let manga = MangaRepository.shared.manga(id: update.mangaID)
        let chapter = ChapterManager.shared.chapter(id: update.chapterID)
        if let manga = manga, let chapter = chapter {
            NavigationLink(destination: ReaderView(manga: manga, chapter: chapter)) {
                HStack(spacing: 6) {
                    CoverView(manga: manga, width: 26)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(manga.title).font(.footnote).lineLimit(1)
                        Text("\(chapter.displayTitle) · \(Format.relativeDate(update.date))")
                            .font(.system(size: 10)).foregroundColor(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    Circle().fill(Color.accentColor).frame(width: 5, height: 5)
                }
            }
        }
    }

    @ViewBuilder private func recentRow(_ entry: HistoryEntry) -> some View {
        let manga = MangaRepository.shared.manga(id: entry.mangaID)
        let chapter = ChapterManager.shared.chapter(id: entry.chapterID)
        if let manga = manga, let chapter = chapter {
            NavigationLink(destination: ReaderView(manga: manga, chapter: chapter)) {
                HStack(spacing: 6) {
                    CoverView(manga: manga, width: 26)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(manga.title).font(.footnote).lineLimit(1)
                        Text("Page \(entry.page + 1) · \(Format.relativeDate(entry.date))")
                            .font(.system(size: 10)).foregroundColor(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
    }

    // MARK: - Data

    private func reload() {
        continueItems = MangaRepository.shared.continueReading(limit: 4)
        updates = UpdateManager.shared.unseen(limit: 4)
        recent = ReadingHistoryManager.shared.recentManga(limit: 4)
    }

    private func refreshLibrary() {
        let entries = MangaRepository.shared.libraryEntries(filter: LibraryFilter()).prefix(5)
        let sources = entries.compactMap { entry -> (Manga, MangaSource)? in
            guard let source = SourceManager.shared.source(for: entry.manga.sourceKey) else { return nil }
            return (entry.manga, source)
        }
        guard !sources.isEmpty else {
            // Offline-only library: refresh local metadata instead.
            reload()
            return
        }
        isRefreshing = true
        let group = DispatchGroup()
        for (manga, source) in sources {
            group.enter()
            ChapterManager.shared.fetch(manga: manga, source: source) { _ in group.leave() }
        }
        group.notify(queue: .main) {
            isRefreshing = false
            reload()
        }
    }
}
