import Foundation

struct EPUBChapterInfo: Equatable {
    let id: String
    let title: String
    let href: String
    let mediaType: String
}

struct EPUBBookInfo {
    var title: String
    var author: String?
    var summary: String?
    var language: String?
    var coverEntry: String?
    var chapters: [EPUBChapterInfo]
}

enum EPUBError: Error, LocalizedError {
    case invalid(String)

    var errorDescription: String? {
        switch self {
        case .invalid(let reason): return "Invalid EPUB: \(reason)"
        }
    }
}

/// Reads EPUB metadata, spine and text without third-party libraries.
final class EPUBParser {
    private let archive: ZipArchive

    init(url: URL) throws {
        archive = try ZipArchive(url: url)
    }

    func parse() throws -> EPUBBookInfo {
        guard let containerData = try archive.data(forEntryNamed: "META-INF/container.xml"),
              let container = String(data: containerData, encoding: .utf8) else {
            throw EPUBError.invalid("missing META-INF/container.xml")
        }
        guard let rootfileTag = TinyXML.openTags("rootfile", in: container).first,
              let opfPath = TinyXML.attribute("full-path", in: rootfileTag) else {
            throw EPUBError.invalid("no rootfile in container.xml")
        }
        guard let opfData = try archive.data(forEntryNamed: opfPath),
              let opf = String(data: opfData, encoding: .utf8) else {
            throw EPUBError.invalid("missing package document \(opfPath)")
        }
        let baseDirectory = (opfPath as NSString).deletingLastPathComponent

        let title = TinyXML.first("dc:title", in: opf) ?? "Untitled"
        let author = TinyXML.first("dc:creator", in: opf)
        let summary = TinyXML.first("dc:description", in: opf)?.strippedHTML()
        let language = TinyXML.first("dc:language", in: opf)

        // Manifest: id -> (path, media type, properties)
        var manifest: [String: (href: String, mediaType: String, properties: String)] = [:]
        for tag in TinyXML.openTags("item", in: opf) {
            guard let id = TinyXML.attribute("id", in: tag),
                  let href = TinyXML.attribute("href", in: tag) else { continue }
            manifest[id] = (resolve(base: baseDirectory, href: href),
                            TinyXML.attribute("media-type", in: tag) ?? "",
                            TinyXML.attribute("properties", in: tag) ?? "")
        }

        // Cover image
        var coverEntry: String?
        if let coverItem = manifest.values.first(where: { $0.properties.contains("cover-image") }) {
            coverEntry = coverItem.href
        } else if let metaCoverTag = TinyXML.openTags("meta", in: opf).first(where: { TinyXML.attribute("name", in: $0) == "cover" }),
                  let coverID = TinyXML.attribute("content", in: metaCoverTag),
                  let item = manifest[coverID] {
            coverEntry = item.href
        } else if let item = manifest.values.first(where: {
            $0.mediaType.hasPrefix("image") && $0.href.lowercased().contains("cover")
        }) {
            coverEntry = item.href
        }

        // Table of contents (EPUB 3 nav or EPUB 2 NCX)
        var tocTitles: [String: String] = [:]
        if let navItem = manifest.values.first(where: { $0.properties.contains("nav") }),
           let navData = try? archive.data(forEntryNamed: navItem.href),
           let nav = String(data: navData, encoding: .utf8) {
            var cursor = nav.startIndex
            while let open = nav.range(of: "<a", options: .caseInsensitive, range: cursor..<nav.endIndex),
                  let openEnd = nav[open.lowerBound...].firstIndex(of: ">"),
                  let close = nav.range(of: "</a>", options: .caseInsensitive,
                                       range: nav.index(after: openEnd)..<nav.endIndex) {
                let openTag = String(nav[open.lowerBound...openEnd])
                if let href = TinyXML.attribute("href", in: openTag) {
                    let title = String(nav[nav.index(after: openEnd)..<close.lowerBound]).strippedHTML()
                    if !title.isEmpty {
                        tocTitles[resolve(base: (navItem.href as NSString).deletingLastPathComponent,
                                          href: href)] = title
                    }
                }
                cursor = close.upperBound
            }
        } else if let ncxItem = manifest.values.first(where: { $0.mediaType.contains("ncx") }),
                  let ncxData = try? archive.data(forEntryNamed: ncxItem.href),
                  let ncx = String(data: ncxData, encoding: .utf8) {
            // Standard NCX: each navPoint has <text>Label</text> then <content src="..."/>.
            let labels = TinyXML.contents(of: "text", in: ncx)
            let targets = TinyXML.openTags("content", in: ncx).compactMap { TinyXML.attribute("src", in: $0) }
            for (label, target) in zip(labels, targets) {
                tocTitles[resolve(base: (ncxItem.href as NSString).deletingLastPathComponent,
                                  href: target)] = label
            }
        }

        // Spine
        var chapters: [EPUBChapterInfo] = []
        for (index, tag) in TinyXML.openTags("itemref", in: opf).enumerated() {
            guard let idref = TinyXML.attribute("idref", in: tag), let item = manifest[idref] else { continue }
            guard item.mediaType.contains("html") || item.mediaType.contains("xml") else { continue }
            let fallbackTitle = ((item.href as NSString).lastPathComponent as NSString).deletingPathExtension
            let title = tocTitles[item.href] ?? fallbackTitle
            chapters.append(EPUBChapterInfo(id: "spine-\(index)", title: title,
                                            href: item.href, mediaType: item.mediaType))
        }
        if chapters.isEmpty {
            for (index, item) in manifest.values.enumerated() where item.mediaType.contains("html") {
                chapters.append(EPUBChapterInfo(id: "item-\(index)",
                                                title: ((item.href as NSString).lastPathComponent as NSString).deletingPathExtension,
                                                href: item.href, mediaType: item.mediaType))
            }
        }
        guard !chapters.isEmpty else { throw EPUBError.invalid("no readable chapters") }

        return EPUBBookInfo(title: title, author: author, summary: summary, language: language,
                            coverEntry: coverEntry, chapters: chapters)
    }

    func text(for chapter: EPUBChapterInfo) throws -> String {
        guard let data = try archive.data(forEntryNamed: chapter.href),
              let html = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
            throw EPUBError.invalid("missing chapter \(chapter.href)")
        }
        return html.strippedHTML()
    }

    func imageData(at entryName: String) -> Data? {
        try? archive.data(forEntryNamed: entryName)
    }

    /// Splits plain text into watch-sized pages at paragraph/sentence boundaries.
    static func paginate(_ text: String, maxCharacters: Int = 900) -> [String] {
        let normalized = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard normalized.count > maxCharacters else { return normalized.isEmpty ? [] : [normalized] }

        var pages: [String] = []
        var current = ""
        for paragraph in normalized.components(separatedBy: "\n") {
            let trimmed = paragraph.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                if !current.isEmpty { current += "\n\n" }
                continue
            }
            if current.count + trimmed.count + 1 <= maxCharacters {
                current += (current.isEmpty ? "" : "\n") + trimmed
            } else {
                if !current.isEmpty { pages.append(current) }
                if trimmed.count <= maxCharacters {
                    current = trimmed
                } else {
                    // Split long paragraphs by sentence-ish chunks.
                    var remainder = trimmed
                    while remainder.count > maxCharacters {
                        let cut = remainder.index(remainder.startIndex, offsetBy: maxCharacters)
                        let window = remainder[..<cut]
                        // Never cut at the very start: that would make no
                        // progress and loop forever on a page beginning with
                        // punctuation.
                        var splitAt = window.lastIndex(where: { ".!? ".contains($0) }) ?? cut
                        if splitAt == remainder.startIndex { splitAt = cut }
                        pages.append(String(remainder[..<splitAt]))
                        remainder = String(remainder[splitAt...]).trimmingCharacters(in: .whitespaces)
                    }
                    current = remainder
                }
            }
        }
        if !current.isEmpty { pages.append(current) }
        return pages
    }

    // MARK: - Path handling

    private func resolve(base: String, href: String) -> String {
        var path = href
        if let hash = path.firstIndex(of: "#") { path = String(path[..<hash]) }
        if let query = path.firstIndex(of: "?") { path = String(path[..<query]) }
        path = path.removingPercentEncoding ?? path
        if path.hasPrefix("/") { path = String(path.dropFirst()) }
        var parts: [String] = base.isEmpty ? [] : base.split(separator: "/").map(String.init)
        for component in path.split(separator: "/").map(String.init) {
            switch component {
            case ".", "": continue
            case "..": if !parts.isEmpty { parts.removeLast() }
            default: parts.append(component)
            }
        }
        return parts.joined(separator: "/")
    }
}

extension String {
    /// Very small HTML to text conversion for EPUB chapters and descriptions.
    func strippedHTML() -> String {
        var text = self
        for tag in ["head", "script", "style", "svg"] {
            while let start = text.range(of: "<\(tag)", options: .caseInsensitive),
                  let end = text.range(of: "</\(tag)>", options: .caseInsensitive,
                                      range: start.upperBound..<text.endIndex) {
                text.removeSubrange(start.lowerBound..<end.upperBound)
            }
        }
        for tag in ["br", "p", "div", "h1", "h2", "h3", "h4", "h5", "h6", "li", "tr", "blockquote"] {
            text = text.replacingOccurrences(of: "</\(tag)>", with: "\n", options: .caseInsensitive)
        }
        // Strip remaining tags.
        var output = ""
        var insideTag = false
        for character in text {
            if character == "<" { insideTag = true; continue }
            if character == ">" { insideTag = false; continue }
            if !insideTag { output.append(character) }
        }
        output = TinyXML.decodeEntities(output)
        // Collapse whitespace but keep paragraph breaks.
        let lines = output.components(separatedBy: "\n").map {
            $0.replacingOccurrences(of: "\t", with: " ")
              .split(separator: " ", omittingEmptySubsequences: true)
              .joined(separator: " ")
              .trimmingCharacters(in: .whitespaces)
        }
        var collapsed: [String] = []
        for line in lines {
            if line.isEmpty && (collapsed.last?.isEmpty ?? true) { continue }
            collapsed.append(line)
        }
        return collapsed.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
