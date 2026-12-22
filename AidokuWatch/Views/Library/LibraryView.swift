import SwiftUI

struct LibraryView: View {
    @ObservedObject private var manager = MangaLibraryManager.shared
    @State private var showFilter = false
    @State private var searchText = ""

    var body: some View {
        List {
            HStack(spacing: 4) {
                Image(systemName: "magnifyingglass").font(.caption2).foregroundColor(.secondary)
                TextField("Search", text: $searchText)
                    .font(.footnote)
                Button {
                    showFilter = true
                } label: {
                    Image(systemName: "line.3.horizontal.decrease.circle")
                        .font(.footnote)
                }
                .buttonStyle(.plain)
            }

            if manager.entries.isEmpty {
                EmptyStateView(icon: "books.vertical", title: "Library is empty",
                               message: "Open a manga in Browse or import a backup.")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
            }

            ForEach(manager.entries) { entry in
                NavigationLink(destination: MangaDetailView(manga: entry.manga)) {
                    libraryRow(entry)
                }
                .swipeActions(edge: .leading, allowsFullSwipe: false) {
                    Button {
                        manager.toggleFavorite(entry)
                    } label: {
                        Label(entry.favorite ? "Unfavorite" : "Favorite",
                              systemImage: entry.favorite ? "heart.slash" : "heart")
                    }
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    Button {
                        manager.remove(entry)
                    } label: {
                        Label("Remove", systemImage: "trash")
                    }
                }
            }
        }
        .onAppear { manager.refresh() }
        .onChange(of: searchText) { text in
            manager.filter.searchText = text
        }
        .sheet(isPresented: $showFilter) {
            LibraryFilterSheet(manager: manager)
        }
    }

    private func libraryRow(_ entry: LibraryEntry) -> some View {
        HStack(spacing: 6) {
            CoverView(manga: entry.manga, width: 32)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 2) {
                    Text(entry.manga.title).font(.footnote).lineLimit(1)
                    if entry.favorite {
                        Image(systemName: "heart.fill").font(.system(size: 8)).foregroundColor(.pink)
                    }
                }
                if entry.unreadCount > 0 {
                    Text("\(entry.unreadCount) unread")
                        .font(.system(size: 10))
                        .foregroundColor(.accentColor)
                } else {
                    Text(entry.chapterCount > 0 ? "All read" : "No chapters")
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                }
                ThinProgressBar(value: entry.chapterCount > 0
                                ? Double(entry.readCount) / Double(entry.chapterCount) : 0)
            }
        }
    }
}
