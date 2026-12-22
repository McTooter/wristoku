import Foundation

/// Tiny, dependency-free XML scanning helpers.
///
/// watchOS supports Foundation's XMLParser, but CBZ/EPUB metadata is small and
/// flat, so a tolerant scanner is both lighter and safer for malformed comics.
enum TinyXML {
    static func ranges(of needle: String, in haystack: String) -> [Range<String.Index>] {
        var result: [Range<String.Index>] = []
        var start = haystack.startIndex
        while let range = haystack.range(of: needle, options: [.caseInsensitive],
                                        range: start..<haystack.endIndex) {
            result.append(range)
            start = range.upperBound
        }
        return result
    }

    /// Open tags for `tag`, e.g. `<item id="1" href="page.xhtml">`.
    static func openTags(_ tag: String, in xml: String) -> [String] {
        var result: [String] = []
        for range in ranges(of: "<\(tag)", in: xml) {
            let after = xml[range.upperBound...]
            guard let first = after.first, first == ">" || first == " " || first == "/" else { continue }
            guard let end = xml[range.lowerBound...].firstIndex(of: ">") else { continue }
            result.append(String(xml[range.lowerBound...end]))
        }
        return result
    }

    static func contents(of tag: String, in xml: String) -> [String] {
        var result: [String] = []
        for range in ranges(of: "<\(tag)", in: xml) {
            let after = xml[range.upperBound...]
            guard let first = after.first, first == ">" || first == " " || first == "/" else { continue }
            guard let openEnd = xml[range.lowerBound...].firstIndex(of: ">") else { continue }
            // Self-closing tag: the character before ">" is "/".
            if openEnd > range.lowerBound, xml[xml.index(before: openEnd)] == "/" { continue }
            let contentStart = xml.index(after: openEnd)
            guard let closeRange = xml.range(of: "</\(tag)>", options: [.caseInsensitive],
                                            range: contentStart..<xml.endIndex) else { continue }
            result.append(decodeEntities(String(xml[contentStart..<closeRange.lowerBound])))
        }
        return result
    }

    static func first(_ tag: String, in xml: String) -> String? {
        contents(of: tag, in: xml).first { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    static func attribute(_ name: String, in openTag: String) -> String? {
        for range in ranges(of: name + "=", in: openTag) {
            if range.lowerBound > openTag.startIndex {
                let previous = openTag[openTag.index(before: range.lowerBound)]
                guard previous == " " || previous == "\n" || previous == "\t" else { continue }
            }
            let rest = openTag[range.upperBound...]
            guard let quote = rest.first, quote == "\"" || quote == "'" else { continue }
            let inner = rest.dropFirst()
            guard let end = inner.firstIndex(of: quote) else { continue }
            return decodeEntities(String(inner[..<end]))
        }
        return nil
    }

    static func decodeEntities(_ text: String) -> String {
        guard text.contains("&") else { return text }
        var result = text
        let named = ["&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": "\"", "&apos;": "'", "&nbsp;": " "]
        for (entity, replacement) in named {
            result = result.replacingOccurrences(of: entity, with: replacement, options: .caseInsensitive)
        }
        // Numeric entities: &#39; and &#x27;
        var output = ""
        var index = result.startIndex
        while index < result.endIndex {
            let character = result[index]
            if character == "&", let semicolon = result[index...].firstIndex(of: ";") {
                let body = result[result.index(after: index)..<semicolon]
                var scalarValue: UInt32?
                if body.hasPrefix("#x") || body.hasPrefix("#X") {
                    scalarValue = UInt32(body.dropFirst(2), radix: 16)
                } else if body.hasPrefix("#") {
                    scalarValue = UInt32(body.dropFirst(), radix: 10)
                }
                if let value = scalarValue, let scalar = Unicode.Scalar(value) {
                    output.append(Character(scalar))
                    index = result.index(after: semicolon)
                    continue
                }
            }
            output.append(character)
            index = result.index(after: index)
        }
        return output
    }
}

// MARK: - ComicInfo.xml

struct ComicMetadata {
    var title: String? = nil
    var series: String? = nil
    var summary: String? = nil
    var writer: String? = nil
    var artist: String? = nil
    var genres: [String] = []
    var language: String? = nil
    var number: Float? = nil
    var volume: Float? = nil
    var pageCount: Int? = nil
}

enum ComicInfo {
    static func parse(_ data: Data) -> ComicMetadata {
        var metadata = ComicMetadata()
        guard let xml = String(data: data, encoding: .utf8)
                ?? String(data: data, encoding: .isoLatin1) else { return metadata }
        metadata.title = TinyXML.first("Title", in: xml)
        metadata.series = TinyXML.first("Series", in: xml)
        metadata.summary = TinyXML.first("Summary", in: xml)
        metadata.writer = TinyXML.first("Writer", in: xml)
        metadata.artist = TinyXML.first("Artist", in: xml) ?? TinyXML.first("Penciller", in: xml)
        metadata.language = TinyXML.first("LanguageISO", in: xml)
        if let number = TinyXML.first("Number", in: xml), let value = Float(number) { metadata.number = value }
        if let volume = TinyXML.first("Volume", in: xml), let value = Float(volume) { metadata.volume = value }
        if let count = TinyXML.first("PageCount", in: xml), let value = Int(count) { metadata.pageCount = value }
        if let genre = TinyXML.first("Genre", in: xml) {
            metadata.genres = genre.split(separator: ",").map {
                $0.trimmingCharacters(in: .whitespaces)
            }.filter { !$0.isEmpty }
        }
        return metadata
    }
}
