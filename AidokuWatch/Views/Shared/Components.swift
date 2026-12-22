import SwiftUI
import UIKit

/// Async cover with memory/disk caching and downsampling.
struct CoverView: View {
    let manga: Manga
    var width: CGFloat = 40

    @State private var image: UIImage?
    @State private var request: ImageRequest?

    private var height: CGFloat { width * 1.4 }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 4)
                .fill(Color.gray.opacity(0.25))
            if let image = image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: "book.closed")
                    .font(.system(size: max(10, width * 0.3)))
                    .foregroundColor(.secondary)
            }
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .onAppear(perform: load)
        .onChange(of: manga.coverPath) { _ in load() }
        .onDisappear { request?.cancel() }
    }

    private func load() {
        request?.cancel()
        let resource: PageResource?
        if let path = manga.coverPath {
            resource = .file(FileStore.coversDirectory.appendingPathComponent(path))
        } else if let url = manga.coverURL {
            resource = .remote(url, headers: [:])
        } else {
            resource = nil
        }
        guard let resource = resource else { return }
        request = ImageCacheManager.shared.load(resource,
                                                targetSize: CGSize(width: width, height: height)) { loaded in
            image = loaded
        }
    }
}

struct MangaRow: View {
    let manga: Manga
    var subtitle: String? = nil
    var badge: String? = nil

    var body: some View {
        HStack(spacing: 6) {
            CoverView(manga: manga, width: 34)
            VStack(alignment: .leading, spacing: 1) {
                Text(manga.title)
                    .font(.footnote)
                    .lineLimit(2)
                if let subtitle = subtitle {
                    Text(subtitle)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            if let badge = badge {
                Text(badge)
                    .font(.caption2.bold())
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    .background(Capsule().fill(Color.accentColor.opacity(0.3)))
            }
        }
    }
}

struct SectionHeader: View {
    let title: String
    var action: (() -> Void)? = nil

    var body: some View {
        HStack {
            Text(title)
                .font(.caption2)
                .foregroundColor(.secondary)
                .textCase(.uppercase)
            Spacer()
            if let action = action {
                Button(action: action) {
                    Image(systemName: "ellipsis")
                        .font(.caption2)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

struct EmptyStateView: View {
    let icon: String
    let title: String
    var message: String? = nil

    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: icon).font(.title3).foregroundColor(.secondary)
            Text(title).font(.footnote).multilineTextAlignment(.center)
            if let message = message {
                Text(message).font(.caption2).foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(.horizontal, 6)
    }
}

struct ErrorStateView: View {
    let message: String
    var retry: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: "exclamationmark.triangle").font(.title3)
            Text(message)
                .font(.caption2)
                .multilineTextAlignment(.center)
                .foregroundColor(.secondary)
            if let retry = retry {
                Button("Retry", action: retry)
            }
        }
        .padding(.horizontal, 6)
    }
}

struct ThinProgressBar: View {
    let value: Double

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.15))
                Capsule()
                    .fill(Color.accentColor)
                    .frame(width: geometry.size.width * CGFloat(min(max(value, 0), 1)))
            }
        }
        .frame(height: 3)
    }
}

struct CircleIconButton: View {
    let systemName: String
    var size: CGFloat = 30
    let action: () -> Void

    var body: some View {
        Button {
            Haptics.play(.tap)
            action()
        } label: {
            Image(systemName: systemName)
                .font(.system(size: size * 0.4, weight: .semibold))
                .frame(width: size, height: size)
                .background(Circle().fill(Color.white.opacity(0.14)))
        }
        .buttonStyle(.plain)
    }
}

/// watchOS 8-compatible replacement for SwiftUI.Stepper, which only ships
/// with watchOS 9 and later. Two plain +/- buttons flank the title.
struct WatchStepper: View {
    let title: String
    @Binding var value: Int
    let range: ClosedRange<Int>
    var step: Int = 1

    private var canDecrease: Bool { value > range.lowerBound }
    private var canIncrease: Bool { value < range.upperBound }

    var body: some View {
        HStack(spacing: 4) {
            Button(action: decrement) {
                Image(systemName: "minus.circle.fill")
                    .font(.title3)
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
            .disabled(!canDecrease)
            .opacity(canDecrease ? 1 : 0.35)

            Text(title)
                .font(.footnote)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)

            Button(action: increment) {
                Image(systemName: "plus.circle.fill")
                    .font(.title3)
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
            .disabled(!canIncrease)
            .opacity(canIncrease ? 1 : 0.35)
        }
    }

    private func decrement() {
        Haptics.play(.tap)
        value = max(range.lowerBound, value - max(1, step))
    }

    private func increment() {
        Haptics.play(.tap)
        value = min(range.upperBound, value + max(1, step))
    }
}
