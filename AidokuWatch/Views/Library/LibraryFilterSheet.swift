import SwiftUI

struct LibraryFilterSheet: View {
    @ObservedObject var manager: MangaLibraryManager
    @Environment(\.presentationMode) private var presentationMode

    var body: some View {
        List {
            Section(header: Text("Show")) {
                ForEach(LibraryFilter.Kind.allCases, id: \.self) { kind in
                    optionRow(kind.label, selected: manager.filter.kind == kind) {
                        manager.filter.kind = kind
                    }
                }
            }

            Section(header: Text("Sort")) {
                ForEach(LibraryFilter.Sort.allCases, id: \.self) { sort in
                    optionRow(sort.label, selected: manager.filter.sort == sort) {
                        manager.filter.sort = sort
                    }
                }
                Toggle("Ascending", isOn: Binding(
                    get: { manager.filter.ascending },
                    set: { manager.filter.ascending = $0 }
                ))
            }

            Section(header: Text("Category")) {
                optionRow("All", selected: manager.filter.categoryID == nil) {
                    manager.filter.categoryID = nil
                }
                ForEach(manager.categories) { category in
                    optionRow(category.name, selected: manager.filter.categoryID == category.id) {
                        manager.filter.categoryID = category.id
                    }
                }
            }

            Button("Done") {
                presentationMode.wrappedValue.dismiss()
            }
        }
    }

    private func optionRow(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.play(.tap)
            action()
        } label: {
            HStack {
                Text(title).font(.footnote)
                Spacer()
                if selected {
                    Image(systemName: "checkmark").font(.caption2)
                }
            }
        }
    }
}
