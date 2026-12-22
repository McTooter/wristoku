import SwiftUI

/// Chapter picker used inside the reader and from manga details.
struct ReaderChapterListView: View {
    @ObservedObject var model: MangaReaderModel
    @Environment(\.presentationMode) private var presentationMode
    @State private var chapters: [Chapter] = []
    @State private var completed: Set<String> = []

    var body: some View {
        List {
            ForEach(chapters) { chapter in
                Button {
                    Haptics.play(.tap)
                    model.open(chapter: chapter)
                    presentationMode.wrappedValue.dismiss()
                } label: {
                    HStack(spacing: 4) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(chapter.displayTitle)
                                .font(.footnote)
                                .lineLimit(1)
                            if let subtitle = chapter.subtitle {
                                Text(subtitle)
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                            }
                        }
                        Spacer(minLength: 2)
                        if chapter.id == model.chapter.id {
                            Image(systemName: "book.fill").font(.caption2)
                        } else if completed.contains(chapter.id) {
                            Image(systemName: "checkmark").font(.caption2).foregroundColor(.secondary)
                        }
                    }
                }
            }
            Button("Cancel") { presentationMode.wrappedValue.dismiss() }
        }
        .onAppear {
            chapters = ChapterManager.shared.chapters(mangaID: model.manga.id, ascending: false)
            completed = MangaRepository.shared.completedChapterIDs(mangaID: model.manga.id)
        }
    }
}
