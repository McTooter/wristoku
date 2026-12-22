import SwiftUI

/// Full-screen manga reader.
struct ReaderView: View {
    @StateObject private var model: MangaReaderModel
    @EnvironmentObject private var settings: SettingsManager
    @State private var showSettings = false
    @State private var showChapters = false

    init(manga: Manga, chapter: Chapter) {
        _model = StateObject(wrappedValue: MangaReaderModel(manga: manga, chapter: chapter))
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            content
            if model.showControls, case .ready = model.state {
                ReaderControlsView(model: model,
                                   showSettings: $showSettings,
                                   showChapters: $showChapters)
                    .transition(.opacity)
            }
        }
        .onAppear { model.start() }
        .onDisappear { model.close() }
        .sheet(isPresented: $showSettings) {
            NavigationView {
                ReaderSettingsView().environmentObject(settings)
            }
        }
        .sheet(isPresented: $showChapters) {
            NavigationView {
                ReaderChapterListView(model: model).environmentObject(settings)
            }
        }
    }

    @ViewBuilder private var content: some View {
        switch model.state {
        case .loading:
            VStack(spacing: 8) {
                ProgressView()
                Text("Loading chapter…").font(.footnote).foregroundColor(.secondary)
            }
        case .failed(let message):
            VStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle")
                Text(message)
                    .font(.footnote)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 8)
                Button("Retry") { model.retry() }
            }
        case .ready:
            if settings.settings.readerLayout == .webtoon || settings.settings.readerLayout == .text {
                ReaderWebtoonView(model: model)
            } else {
                ReaderPagedView(model: model)
            }
        case .endOfChapter:
            ReaderTransitionView(model: model)
        }
    }
}
