import Foundation

/// Pure Swift DEFLATE (RFC 1951) decompressor.
///
/// watchOS ships no ZIP reader and we cannot rely on third-party packages,
/// so CBZ/EPUB support is built on this small inflater. It follows the
/// canonical Huffman algorithm used by zlib's `puff` reference decoder.
enum InflateError: Error, LocalizedError {
    case corrupt(String)

    var errorDescription: String? {
        switch self {
        case .corrupt(let reason): return "Corrupt compressed data: \(reason)"
        }
    }
}

private struct BitReader {
    let data: [UInt8]
    var byteOffset = 0
    var bitOffset = 0

    mutating func bit() throws -> Int {
        guard byteOffset < data.count else {
            throw InflateError.corrupt("unexpected end of data")
        }
        let value = (Int(data[byteOffset]) >> bitOffset) & 1
        bitOffset += 1
        if bitOffset == 8 {
            bitOffset = 0
            byteOffset += 1
        }
        return value
    }

    mutating func bits(_ count: Int) throws -> Int {
        var value = 0
        for index in 0..<count {
            value |= try bit() << index
        }
        return value
    }

    mutating func alignToByte() {
        if bitOffset != 0 {
            bitOffset = 0
            byteOffset += 1
        }
    }
}

private struct Huffman {
    var counts = [Int](repeating: 0, count: 16)
    var symbols: [Int] = []

    init(lengths: [Int]) throws {
        for length in lengths where length > 0 {
            guard length < 16 else { throw InflateError.corrupt("bad code length") }
            counts[length] += 1
        }
        var left = 1
        for length in 1..<16 {
            left <<= 1
            left -= counts[length]
            if left < 0 { throw InflateError.corrupt("over-subscribed Huffman tree") }
        }
        var offsets = [Int](repeating: 0, count: 16)
        for length in 1..<15 {
            offsets[length + 1] = offsets[length] + counts[length]
        }
        let symbolCount = lengths.reduce(0) { $0 + ($1 > 0 ? 1 : 0) }
        symbols = [Int](repeating: 0, count: symbolCount)
        for (symbol, length) in lengths.enumerated() where length > 0 {
            symbols[offsets[length]] = symbol
            offsets[length] += 1
        }
    }

    func decode(_ reader: inout BitReader) throws -> Int {
        var code = 0
        var first = 0
        var index = 0
        for length in 1...15 {
            code |= try reader.bit()
            let count = counts[length]
            if code - count < first {
                return symbols[index + (code - first)]
            }
            index += count
            first = (first + count) << 1
            code <<= 1
        }
        throw InflateError.corrupt("invalid Huffman code")
    }
}

enum Inflater {
    private static let lengthBase: [Int] = [
        3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31,
        35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258
    ]
    private static let lengthExtra: [Int] = [
        0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2,
        3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0
    ]
    private static let distanceBase: [Int] = [
        1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193,
        257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577
    ]
    private static let distanceExtra: [Int] = [
        0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6,
        7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13
    ]

    /// Default ceiling for a single inflated entry. CBZ/EPUB pages are far
    /// smaller; the cap only stops a corrupt or malicious stream (zip bomb)
    /// from exhausting memory on a 512 MB watch.
    static let defaultMaxOutputSize = 96 * 1024 * 1024

    static func inflate(_ data: [UInt8], expectedSize: Int? = nil,
                        maxOutputSize: Int = defaultMaxOutputSize) throws -> [UInt8] {
        var reader = BitReader(data: data)
        var output: [UInt8] = []
        let limit: Int
        if let expectedSize = expectedSize, expectedSize > 0 {
            limit = min(expectedSize, maxOutputSize)
            output.reserveCapacity(min(expectedSize, 64 * 1024 * 1024))
        } else {
            limit = maxOutputSize
        }

        var isFinal = false
        while !isFinal {
            isFinal = try reader.bit() == 1
            let type = try reader.bits(2)
            switch type {
            case 0:
                reader.alignToByte()
                let length = try reader.bits(16)
                let inverse = try reader.bits(16)
                guard length == (~inverse & 0xFFFF) else {
                    throw InflateError.corrupt("stored block length mismatch")
                }
                try ensureRoom(&output, count: length, limit: limit)
                for _ in 0..<length {
                    output.append(UInt8(try reader.bits(8)))
                }
            case 1:
                var lengths = [Int](repeating: 0, count: 288)
                for symbol in 0..<144 { lengths[symbol] = 8 }
                for symbol in 144..<256 { lengths[symbol] = 9 }
                for symbol in 256..<280 { lengths[symbol] = 7 }
                for symbol in 280..<288 { lengths[symbol] = 8 }
                let literal = try Huffman(lengths: lengths)
                let distance = try Huffman(lengths: [Int](repeating: 5, count: 30))
                try inflateBlock(&reader, literal: literal, distance: distance, into: &output, limit: limit)
            case 2:
                try inflateDynamicBlock(&reader, into: &output, limit: limit)
            default:
                throw InflateError.corrupt("invalid block type")
            }
        }

        if let expectedSize = expectedSize, expectedSize > 0, output.count != expectedSize {
            throw InflateError.corrupt("size mismatch: expected \(expectedSize), got \(output.count)")
        }
        return output
    }

    /// Rejects a block that would push the output past the memory ceiling.
    private static func ensureRoom(_ output: inout [UInt8], count: Int, limit: Int) throws {
        guard count <= limit - output.count else {
            throw InflateError.corrupt("output exceeds the \(limit) byte limit")
        }
    }

    private static func inflateDynamicBlock(_ reader: inout BitReader, into output: inout [UInt8],
                                            limit: Int) throws {
        let literalCount = try reader.bits(5) + 257
        let distanceCount = try reader.bits(5) + 1
        let codeLengthCount = try reader.bits(4) + 4
        guard literalCount <= 286, distanceCount <= 30 else {
            throw InflateError.corrupt("bad dynamic block counts")
        }

        let order = [16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15]
        var codeLengths = [Int](repeating: 0, count: 19)
        for index in 0..<codeLengthCount {
            codeLengths[order[index]] = try reader.bits(3)
        }
        let codeLengthCode = try Huffman(lengths: codeLengths)

        var lengths: [Int] = []
        lengths.reserveCapacity(literalCount + distanceCount)
        while lengths.count < literalCount + distanceCount {
            let symbol = try codeLengthCode.decode(&reader)
            switch symbol {
            case 0...15:
                lengths.append(symbol)
            case 16:
                guard let previous = lengths.last else {
                    throw InflateError.corrupt("repeat with no previous length")
                }
                let repeatCount = try reader.bits(2) + 3
                for _ in 0..<repeatCount { lengths.append(previous) }
            case 17:
                let repeatCount = try reader.bits(3) + 3
                for _ in 0..<repeatCount { lengths.append(0) }
            case 18:
                let repeatCount = try reader.bits(7) + 11
                for _ in 0..<repeatCount { lengths.append(0) }
            default:
                throw InflateError.corrupt("bad code length symbol")
            }
            if lengths.count > literalCount + distanceCount {
                throw InflateError.corrupt("too many code lengths")
            }
        }

        let literalLengths = Array(lengths[0..<literalCount])
        let distanceLengths = Array(lengths[literalCount..<(literalCount + distanceCount)])
        let literal = try Huffman(lengths: literalLengths)
        let distance = try Huffman(lengths: distanceLengths)
        try inflateBlock(&reader, literal: literal, distance: distance, into: &output, limit: limit)
    }

    private static func inflateBlock(_ reader: inout BitReader, literal: Huffman,
                                     distance: Huffman, into output: inout [UInt8],
                                     limit: Int) throws {
        while true {
            let symbol = try literal.decode(&reader)
            if symbol < 256 {
                try ensureRoom(&output, count: 1, limit: limit)
                output.append(UInt8(symbol))
            } else if symbol == 256 {
                return
            } else {
                let index = symbol - 257
                guard index < lengthBase.count else {
                    throw InflateError.corrupt("bad length symbol")
                }
                let length = lengthBase[index] + (try reader.bits(lengthExtra[index]))
                let distanceSymbol = try distance.decode(&reader)
                guard distanceSymbol < distanceBase.count else {
                    throw InflateError.corrupt("bad distance symbol")
                }
                let back = distanceBase[distanceSymbol] + (try reader.bits(distanceExtra[distanceSymbol]))
                guard back <= output.count else {
                    throw InflateError.corrupt("distance beyond output")
                }
                try ensureRoom(&output, count: length, limit: limit)
                let start = output.count - back
                for offset in 0..<length {
                    output.append(output[start + offset])
                }
            }
        }
    }
}
