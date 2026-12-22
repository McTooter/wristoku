import SwiftUI

/// Overlay controls shown when tapping the center of the page.
struct ReaderControlsView: View {
    @ObservedObject var model: MangaReaderModel
    @ObservedObject private var downloads = DownloadManager.shared
    @EnvironmentObject private var settings: SettingsManager
    @Binding var showSettings: Bool
    @Binding var showChapters: Bool

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 4) {
                Text(model.chapter.displayTitle)
                    .font(.footnote)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 2)
                if settings.settings.showPageNumber {
                    Text("\(min(model.currentPage + 1, model.pages.count))/\(model.pages.count)")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }

            Spacer(minLength: 0)

            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.2))
                    Capsule()
                        .fill(Color.accentColor)
                        .frame(width: geometry.size.width * progress)
                }
            }
            .frame(height: 3)

            HStack(spacing: 5) {
                circleButton("list.bullet") { showChapters = true }
                circleButton("backward.fill") { model.openPreviousChapter() }
                circleButton(model.autoAdvance ? "pause.fill" : "play.fill") { model.toggleAutoAdvance() }
                circleButton(downloadIcon) { toggleDownload() }
                circleButton("gear") { showSettings = true }
            }
            .padding(.top, 2)
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 6)
        .background(
            LinearGradient(gradient: Gradient(colors: [.black.opacity(0.55), .black.opacity(0.1)]),
                           startPoint: .top, endPoint: .bottom)
        )
    }

    private var progress: CGFloat {
        guard !model.pages.isEmpty else { return 0 }
        return CGFloat(model.currentPage + 1) / CGFloat(model.pages.count)
    }

    private var downloadIcon: String {
        guard let record = downloads.record(chapterID: model.chapter.id) else {
            return "arrow.down.circle"
        }
        switch record.state {
        case .completed: return "trash"
        case .downloading, .queued: return "pause.circle"
        case .paused, .failed: return "arrow.clockwise.circle"
        }
    }

    private func toggleDownload() {
        let chapter = model.chapter
        if let record = downloads.record(chapterID: chapter.id) {
            switch record.state {
            case .completed: downloads.delete(chapterID: chapter.id)
            case .downloading, .queued: downloads.pause(chapterID: chapter.id)
            case .paused, .failed: downloads.resume(chapterID: chapter.id)
            }
        } else {
            downloads.enqueue(manga: model.manga, chapter: chapter)
        }
    }

    private func circleButton(_ systemName: String, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.play(.tap)
            action()
        } label: {
            Image(systemName: systemName)
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 28, height: 28)
                .background(Circle().fill(Color.white.opacity(0.16)))
        }
        .buttonStyle(.plain)
    }
}
