import SwiftUI

/// Imports files by URL: CBZ/EPUB into Local Files, AIB/JSON as backups.
struct ImportView: View {
    @State private var urlText = ""
    @State private var message: String?
    @State private var isWorking = false

    var body: some View {
        List {
            Section(header: Text("From URL")) {
                TextField("https://â€¦/file.cbz", text: $urlText)
                    .font(.caption2)
                Button {
                    importURL()
                } label: {
                    if isWorking {
                        HStack { ProgressView(); Text("Importingâ€¦").font(.footnote) }
                    } else {
                        Label("Download & Import", systemImage: "arrow.down.circle")
                            .font(.footnote)
                    }
                }
                .disabled(isWorking || urlText.trimmingCharacters(in: .whitespaces).isEmpty)
            }

            if let message = message {
                Text(message).font(.caption2)
            }

            Section(header: Text("Other ways")) {
                Text("The app also receives files from a paired iPhone over WatchConnectivity. Files land in Local Files (CBZ/EPUB) or are imported as backups (AIB/JSON).")
                    .font(.system(size: 10))
                    .foregroundColor(.secondary)
                Text("Supported: .cbz, .epub, .aib, .json")
                    .font(.system(size: 10))
                    .foregroundColor(.secondary)
            }
        }
    }

    private func importURL() {
        isWorking = true
        message = nil
        FileImportManager.importFromURL(urlText) { result in
            isWorking = false
            switch result {
            case .success(let text): message = text
            case .failure(let error): message = error.localizedDescription
            }
        }
    }
}
