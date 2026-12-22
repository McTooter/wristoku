import SwiftUI

/// End-of-chapter screen with the next chapter action.
struct ReaderTransitionView: View {
    @ObservedObject var model: MangaReaderModel

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: model.hasNextChapter ? "checkmark.circle" : "flag.checkered")
                .font(.title3)
            Text(model.hasNextChapter ? "Chapter Complete" : "End of Manga")
                .font(.headline)
            Text(model.chapter.displayTitle)
                .font(.footnote)
                .foregroundColor(.secondary)
                .lineLimit(2)
                .multilineTextAlignment(.center)

            if model.hasNextChapter {
                Button("Next Chapter") { model.openNextChapter() }
            }
            Button("Stay Here") { model.dismissEndTransition() }
        }
        .padding(.horizontal, 8)
    }
}
