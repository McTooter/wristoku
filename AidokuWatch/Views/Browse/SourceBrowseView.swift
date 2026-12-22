import SwiftUI

struct SourceBrowseView: View {
    let record: SourceRecord

    @State private var source: MangaSource?
    @State private var popular: [Manga] = []
    @State private var latest: [Manga] = []
    @State private var popularPage = 1
    @State private var latestPage = 1
    @State private var popularHasMore = true
    @State private var latestHasMore = true
    @State private var searchResults: [Manga]?
    @State private var searchPage = 1
    @State private var searchHasMore = true
    @State private var query = ""
    @State private var isLoading = false
    @State private var error: String?

    var body: some View {
        List {
            HStack(spacing: 4) {
                TextField("Search", text: $query)
                    .font(.footnote)
                Button {
                    search(reset: true)
                } label: {
                    Image(systemName: "magnifyingglass").font(.footnote)
                }
                .buttonStyle(.plain)
            }

            if let error = error {
                ErrorStateView(message: error, retry: load)
            }

            if let results = searchResults {
                Section {
                    Button {
                        searchResults = nil
                        query = ""
                    } label: {
                        Label("Clear search", systemImage: "xmark.circle").font(.caption2)
                    }
                }
                Section(header: Text("Results")) {
                    ForEach(results) { manga in
                        NavigationLink(destination: MangaDetailView(manga: manga)) {
                            MangaRow(manga: manga)
                        }
                    }
                    if results.isEmpty && !isLoading {
                        Text("No results").font(.caption2).foregroundColor(.secondary)
                    }
                    if searchHasMore && !results.isEmpty {
                        Button("Load more") { search(reset: false) }
                    }
                }
            } else {
                if !popular.isEmpty {
                    Section(header: Text("Popular")) {
                        ForEach(popular) { manga in
                            NavigationLink(destination: MangaDetailView(manga: manga)) {
                                MangaRow(manga: manga)
                            }
                        }
                        if popularHasMore {
                            Button("More") { loadPopular(more: true) }
                        }
                    }
                }
                if !latest.isEmpty {
                    Section(header: Text("Latest")) {
                        ForEach(latest) { manga in
                            NavigationLink(destination: MangaDetailView(manga: manga)) {
                                MangaRow(manga: manga)
                            }
                        }
                        if latestHasMore {
                            Button("More") { loadLatest(more: true) }
                        }
                    }
                }
            }

            if isLoading {
                HStack { Spacer(); ProgressView(); Spacer() }
            }
        }
        .onAppear {
            if source == nil {
                source = SourceManager.shared.source(for: record.key)
                load()
            }
        }
    }

    // MARK: - Loading

    private func load() {
        error = nil
        popularPage = 1
        latestPage = 1
        popularHasMore = true
        latestHasMore = true
        isLoading = true
        guard let source = source else {
            isLoading = false
            error = "This source is not available."
            return
        }
        if source.supportsPopular {
            source.popularManga(page: 1) { result in
                isLoading = false
                switch result {
                case .success(let manga):
                    popular = manga
                    popularHasMore = !manga.isEmpty
                case .failure(let failure):
                    error = failure.localizedDescription
                }
                loadLatestInitial()
            }
        } else {
            isLoading = false
            loadLatestInitial()
        }
    }

    private func loadLatestInitial() {
        guard let source = source, source.supportsLatest else { return }
        source.latestManga(page: 1) { result in
            if case .success(let manga) = result {
                latest = manga
                latestHasMore = !manga.isEmpty
            }
        }
    }

    private func loadPopular(more: Bool) {
        guard let source = source else { return }
        isLoading = true
        let page = more ? popularPage + 1 : 1
        source.popularManga(page: page) { result in
            isLoading = false
            switch result {
            case .success(let manga):
                popularPage = page
                popular = more ? popular + manga : manga
                popularHasMore = !manga.isEmpty
            case .failure(let failure):
                error = failure.localizedDescription
            }
        }
    }

    private func loadLatest(more: Bool) {
        guard let source = source else { return }
        isLoading = true
        let page = more ? latestPage + 1 : 1
        source.latestManga(page: page) { result in
            isLoading = false
            switch result {
            case .success(let manga):
                latestPage = page
                latest = more ? latest + manga : manga
                latestHasMore = !manga.isEmpty
            case .failure(let failure):
                error = failure.localizedDescription
            }
        }
    }

    private func search(reset: Bool) {
        guard let source = source else { return }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            searchResults = nil
            return
        }
        guard source.supportsSearch else {
            error = "Search is not supported by this source."
            return
        }
        isLoading = true
        error = nil
        let page = reset ? 1 : searchPage + 1
        source.searchManga(query: trimmed, page: page) { result in
            isLoading = false
            switch result {
            case .success(let manga):
                searchPage = page
                searchHasMore = !manga.isEmpty
                if reset {
                    searchResults = manga
                } else {
                    searchResults = (searchResults ?? []) + manga
                }
            case .failure(let failure):
                error = failure.localizedDescription
            }
        }
    }
}
