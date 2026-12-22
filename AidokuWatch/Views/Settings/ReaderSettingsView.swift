import SwiftUI

/// Reader behaviour and appearance.
struct ReaderSettingsView: View {
    @EnvironmentObject private var settings: SettingsManager
    @Environment(\.presentationMode) private var presentationMode

    private var speedBinding: Binding<Int> {
        Binding(
            get: { Int(settings.settings.autoScrollSpeed) },
            set: { value in settings.update { $0.autoScrollSpeed = Double(value) } }
        )
    }

    var body: some View {
        List {
            Section(header: Text("Reader")) {
                Picker("Layout", selection: settings.binding(\.readerLayout)) {
                    ForEach(ReaderLayout.allCases, id: \.self) { layout in
                        Text(layout.label).tag(layout)
                    }
                }
                Picker("Direction", selection: settings.binding(\.readingDirection)) {
                    ForEach(ReadingDirection.allCases, id: \.self) { direction in
                        Text(direction.label).tag(direction)
                    }
                }
                Picker("Image", selection: settings.binding(\.imageScaleMode)) {
                    ForEach(ImageScaleMode.allCases, id: \.self) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                Toggle("Double-tap zoom", isOn: settings.binding(\.doubleTapZoom))
                Toggle("Page animation", isOn: settings.binding(\.animatePageTransitions))
                Toggle("Invert tap zones", isOn: settings.binding(\.tapZonesInverted))
                Toggle("Page number", isOn: settings.binding(\.showPageNumber))
                Toggle("Haptics", isOn: settings.binding(\.hapticsEnabled))
                WatchStepper(title: "Auto-scroll \(Int(settings.settings.autoScrollSpeed))",
                             value: speedBinding, range: 10...120, step: 10)
            }

            Section(header: Text("Appearance")) {
                Picker("Theme", selection: settings.binding(\.appearance)) {
                    ForEach(AppearanceMode.allCases, id: \.self) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
            }

            Section(header: Text("Library")) {
                Toggle("Chapters newest first",
                       isOn: Binding(get: { !settings.settings.chapterSortAscending },
                                     set: { newestFirst in
                                         settings.update { $0.chapterSortAscending = !newestFirst }
                                     }))
            }

            Button("Done") {
                presentationMode.wrappedValue.dismiss()
            }
        }
        .navigationTitle("Reading")
    }
}
