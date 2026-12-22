import SwiftUI

struct MangaDetailView: View {
    @StateObject private var model: MangaDetailModel
    @ObservedObject private var downloads = DownloadManager.shared
    @State private var showCategories = false
    @State private var showTracking = false

    init(manga: Manga) {
        _model = StateObject(wrappedValue: MangaDetailModel(manga: manga))
    }

    var body: some View {
        List {
            Section {
                HStack(alignment: .top, spacing: 6) {
                    CoverView(manga: model.manga, width: 42)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(model.manga.title).font(.footnote.bold()).lineLimit(3)
                        if let author = model.manga.author {
                            Text(author).font(.system(size: 10)).foregroundColor(.secondary).lineLimit(1)
                        }
                        Text(model.manga.status.label)
                            .font(.system(size: 9))
                            .foregroundColor(.secondary)
                    }
                }
                if let summary = model.manga.summary, !summary.isEmpty {
                    Text(summary)
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                        .lineLimit(5)
                }
                if !model.manga.genres.isEmpty {
                    Text(model.manga.genres.joined(separator: ", "))
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                        .lineLimit(2)
                }
            }

            Section {
                readButton
                HStack(spacing: 8) {
                    CircleIconButton(systemName: model.isInLibrary ? "heart.fill" : "heart") {
                        model.toggleLibrary()
                    }
                    CircleIconButton(systemName: "tag") { showCategories = true }
                    CircleIconButton(systemName: "chart.bar") { showTracking = true }
                    CircleIconButton(systemName: "arrow.clockwise") { model.loadChapters() }
                }
            }

            Section(header: Text("Chapters (\(model.chapters.count))")) {
                if model.isLoading {
                    HStack { Spacer(); ProgressView(); Spacer() }
                }
                if let error = model.error {
                    ErrorStateView(message: error, retry: model.loadChapters)
                }
                ForEach(model.chapters) { chapter in
                    chapterRow(chapter)
                }
                if model.chapters.isEmpty && !model.isLoading {
                    Text("No chapters loaded").font(.caption2).foregroundColor(.secondary)
                }
            }
        }
        .onAppear { model.start() }
        .sheet(isPresented: $showCategories) {
            MangaCategorySheet(mangaID: model.manga.id)
        }
        .sheet(isPresented: $showTracking) {
            MangaTrackingView(manga: model.manga)
        }
    }

    @ViewBuilder private var readButton: some View {
        if let chapter = model.nextChapter {
            NavigationLink(destination: ReaderView(manga: model.manga, chapter: chapter)) {
                Label("Read \(chapter.displayTitle)", systemImage: "book")
                    .font(.footnote)
            }
        } else {
            Button {
                model.loadChapters()
            } label: {
                Label("Load Chapters", systemImage: "arrow.clockwise").font(.footnote)
            }
        }
    }

    @ViewBuilder private func chapterRow(_ chapter: Chapter) -> some View {
        NavigationLink(destination: ReaderView(manga: model.manga, chapter: chapter)) {
            HStack(spacing: 4) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(chapter.displayTitle).font(.footnote).lineLimit(1)
                    if let subtitle = chapter.subtitle {
                        Text(subtitle).font(.system(size: 10)).foregroundColor(.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                if model.isDownloaded(chapter) {
                    Image(systemName: "arrow.down.circle.fill").font(.system(size: 9))
                }
                if model.completedIDs.contains(chapter.id) {
                    Image(systemName: "checkmark").font(.system(size: 9)).foregroundColor(.secondary)
                }
            }
        }
        .swipeActions(edge: .leading, allowsFullSwipe: false) {
            if model.completedIDs.contains(chapter.id) {
                Button { model.markUnread(chapter) } label: { Label("Unread", systemImage: "circle") }
            } else {
                Button { model.markRead(chapter) } label: { Label("Read", systemImage: "checkmark") }
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if model.isDownloaded(chapter) {
                Button {
                    DownloadManager.shared.delete(chapterID: chapter.id)
                } label: {
                    Label("Delete", systemImage: "trash")
                }
            } else {
                Button { model.download(chapter) } label: {
                    Label("Download", systemImage: "arrow.down.circle")
                }
            }
        }
    }
}
