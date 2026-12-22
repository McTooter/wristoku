import Foundation

enum ZipError: Error, LocalizedError {
    case invalidArchive
    case zip64Unsupported
    case encryptedEntry
    case unsupportedCompression(UInt16)
    case checksumMismatch
    case entryNotFound(String)

    var errorDescription: String? {
        switch self {
        case .invalidArchive: return "Not a valid ZIP/CBZ archive."
        case .zip64Unsupported: return "ZIP64 archives are not supported on watchOS."
        case .encryptedEntry: return "Password-protected archives are not supported."
        case .unsupportedCompression(let method): return "Unsupported compression method \(method)."
        case .checksumMismatch: return "The archive entry is damaged (checksum mismatch)."
        case .entryNotFound(let name): return "Missing file in archive: \(name)"
        }
    }
}

/// Minimal, memory-conscious ZIP reader for CBZ/EPUB files.
final class ZipArchive {
    struct Entry {
        let name: String
        let method: UInt16
        let flags: UInt16
        let crc32: UInt32
        let compressedSize: Int
        let uncompressedSize: Int
        let localHeaderOffset: Int

        var isDirectory: Bool { name.hasSuffix("/") }
        var isEncrypted: Bool { flags & 0x0001 != 0 }
    }

    private let handle: FileHandle
    private(set) var entries: [Entry] = []

    init(url: URL) throws {
        handle = try FileHandle(forReadingFrom: url)
        entries = try Self.readCentralDirectory(handle: handle)
    }

    deinit {
        try? handle.close()
    }

    // MARK: - Parsing

    private static func readCentralDirectory(handle: FileHandle) throws -> [Entry] {
        let fileSize = try handle.seekToEnd()
        guard fileSize >= 22 else { throw ZipError.invalidArchive }
        let tailLength = Int(min(fileSize, 66_000))
        let tailOffset = fileSize - UInt64(tailLength)
        try handle.seek(toOffset: tailOffset)
        guard let tail = try handle.read(upToCount: tailLength) else { throw ZipError.invalidArchive }

        // End Of Central Directory signature 0x06054b50, searched backwards.
        // A candidate is only accepted when its comment length reaches exactly
        // to the end of the file: the signature can also appear inside a
        // ZIP comment, and a false match would read garbage as the directory.
        var eocdOffset: Int?
        if tailLength >= 22 {
            var index = tailLength - 22
            while index >= 0 {
                if tail.u32(index) == 0x06054B50,
                   index + 22 + Int(tail.u16(index + 20)) == tailLength {
                    eocdOffset = index
                    break
                }
                index -= 1
            }
        }
        guard let eocd = eocdOffset else { throw ZipError.invalidArchive }

        let diskNumber = tail.u16(eocd + 4)
        let centralDisk = tail.u16(eocd + 6)
        let entryCountRaw = tail.u16(eocd + 10)
        let centralSizeRaw = tail.u32(eocd + 12)
        let centralOffsetRaw = tail.u32(eocd + 16)

        guard diskNumber == 0, centralDisk == 0 else { throw ZipError.invalidArchive }
        if entryCountRaw == 0xFFFF || centralSizeRaw == 0xFFFF_FFFF || centralOffsetRaw == 0xFFFF_FFFF {
            throw ZipError.zip64Unsupported
        }
        // watchOS uses a 32-bit Int: UInt32 values above Int.max cannot be
        // represented as byte counts, so reject them instead of trapping.
        guard let entryCount = Int(exactly: entryCountRaw),
              let centralSize = Int(exactly: centralSizeRaw),
              let centralOffset = Int(exactly: centralOffsetRaw) else {
            throw ZipError.invalidArchive
        }

        try handle.seek(toOffset: UInt64(centralOffset))
        guard let directory = try handle.read(upToCount: centralSize), directory.count == centralSize else {
            throw ZipError.invalidArchive
        }

        var entries: [Entry] = []
        entries.reserveCapacity(entryCount)
        var offset = 0
        while offset + 46 <= directory.count, directory.u32(offset) == 0x02014B50 {
            let flags = directory.u16(offset + 8)
            let method = directory.u16(offset + 10)
            let crc = directory.u32(offset + 16)
            let compressedRaw = directory.u32(offset + 20)
            let uncompressedRaw = directory.u32(offset + 24)
            let nameLength = Int(directory.u16(offset + 28))
            let extraLength = Int(directory.u16(offset + 30))
            let commentLength = Int(directory.u16(offset + 32))
            let localOffsetRaw = directory.u32(offset + 42)

            guard offset + 46 + nameLength <= directory.count else { throw ZipError.invalidArchive }
            let nameData = directory.subdata(in: (offset + 46)..<(offset + 46 + nameLength))
            let name = String(data: nameData, encoding: .utf8)
                ?? String(data: nameData, encoding: .isoLatin1)
                ?? "entry"

            // ZIP64 sizes would be 0xFFFFFFFF; reject clearly.
            if compressedRaw == 0xFFFF_FFFF || uncompressedRaw == 0xFFFF_FFFF
                || localOffsetRaw == 0xFFFF_FFFF {
                throw ZipError.zip64Unsupported
            }
            guard let compressed = Int(exactly: compressedRaw),
                  let uncompressed = Int(exactly: uncompressedRaw),
                  let localOffset = Int(exactly: localOffsetRaw) else {
                throw ZipError.invalidArchive
            }

            entries.append(Entry(name: name, method: method, flags: flags, crc32: crc,
                                 compressedSize: compressed, uncompressedSize: uncompressed,
                                 localHeaderOffset: localOffset))
            offset += 46 + nameLength + extraLength + commentLength
        }
        guard entries.count == entryCount else { throw ZipError.invalidArchive }
        return entries
    }

    // MARK: - Reading

    func entry(named name: String) -> Entry? {
        entries.first { $0.name == name }
    }

    func data(for entry: Entry) throws -> Data {
        guard !entry.isEncrypted else { throw ZipError.encryptedEntry }

        try handle.seek(toOffset: UInt64(entry.localHeaderOffset))
        guard let header = try handle.read(upToCount: 30), header.count == 30,
              header.u32(0) == 0x04034B50 else {
            throw ZipError.invalidArchive
        }
        let nameLength = Int(header.u16(26))
        let extraLength = Int(header.u16(28))
        let dataOffset = entry.localHeaderOffset + 30 + nameLength + extraLength
        try handle.seek(toOffset: UInt64(dataOffset))
        guard let compressed = try handle.read(upToCount: entry.compressedSize),
              compressed.count == entry.compressedSize else {
            throw ZipError.invalidArchive
        }

        let bytes: [UInt8]
        switch entry.method {
        case 0:
            bytes = [UInt8](compressed)
        case 8:
            bytes = try Inflater.inflate([UInt8](compressed), expectedSize: entry.uncompressedSize)
        default:
            throw ZipError.unsupportedCompression(entry.method)
        }

        if entry.crc32 != 0, CRC32.checksum(bytes) != entry.crc32 {
            throw ZipError.checksumMismatch
        }
        return Data(bytes)
    }

    func data(forEntryNamed name: String) throws -> Data? {
        guard let entry = entry(named: name) else { return nil }
        return try data(for: entry)
    }

    /// Image entries in natural (page 2 < page 10) order, ignoring metadata folders.
    func imageEntries() -> [Entry] {
        let imageExtensions: Set<String> = ["jpg", "jpeg", "png", "webp", "gif", "heic", "bmp"]
        return entries
            .filter { entry in
                guard !entry.isDirectory else { return false }
                if entry.name.hasPrefix("__MACOSX/") { return false }
                if entry.name.split(separator: "/").contains(where: { $0.hasPrefix(".") }) { return false }
                let ext = (entry.name as NSString).pathExtension.lowercased()
                return imageExtensions.contains(ext)
            }
            .sorted { Self.naturalCompare($0.name, $1.name) }
    }

    /// Human readable page title from a file name.
    static func pageTitle(for name: String) -> String {
        (name as NSString).lastPathComponent
    }

    // MARK: - Natural sorting

    static func naturalCompare(_ lhs: String, _ rhs: String) -> Bool {
        let left = Array(lhs.lowercased().unicodeScalars)
        let right = Array(rhs.lowercased().unicodeScalars)
        var i = 0
        var j = 0
        while i < left.count && j < right.count {
            let l = left[i]
            let r = right[j]
            if CharacterSet.decimalDigits.contains(l), CharacterSet.decimalDigits.contains(r) {
                var leftNumber = 0
                var rightNumber = 0
                var leftDigits = 0
                while i < left.count, CharacterSet.decimalDigits.contains(left[i]) {
                    // Saturate instead of overflowing on absurdly long numbers.
                    if leftNumber < Int.max / 10 {
                        leftNumber = leftNumber * 10 + Int(left[i].value - 48)
                    }
                    i += 1
                    leftDigits += 1
                }
                var rightDigits = 0
                while j < right.count, CharacterSet.decimalDigits.contains(right[j]) {
                    if rightNumber < Int.max / 10 {
                        rightNumber = rightNumber * 10 + Int(right[j].value - 48)
                    }
                    j += 1
                    rightDigits += 1
                }
                if leftNumber != rightNumber { return leftNumber < rightNumber }
                if leftDigits != rightDigits { return leftDigits < rightDigits }
            } else {
                if l != r { return l.value < r.value }
                i += 1
                j += 1
            }
        }
        return left.count < right.count
    }
}

// MARK: - Binary helpers

extension Data {
    func u16(_ offset: Int) -> UInt16 {
        guard offset + 2 <= count else { return 0 }
        return UInt16(self[startIndex + offset])
            | (UInt16(self[startIndex + offset + 1]) << 8)
    }

    func u32(_ offset: Int) -> UInt32 {
        guard offset + 4 <= count else { return 0 }
        return UInt32(self[startIndex + offset])
            | (UInt32(self[startIndex + offset + 1]) << 8)
            | (UInt32(self[startIndex + offset + 2]) << 16)
            | (UInt32(self[startIndex + offset + 3]) << 24)
    }
}

enum CRC32 {
    private static let table: [UInt32] = {
        (0..<256).map { index -> UInt32 in
            var value = UInt32(index)
            for _ in 0..<8 {
                value = (value & 1) != 0 ? (0xEDB88320 ^ (value >> 1)) : (value >> 1)
            }
            return value
        }
    }()

    static func checksum(_ bytes: [UInt8]) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in bytes {
            crc = table[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8)
        }
        return crc ^ 0xFFFF_FFFF
    }
}
