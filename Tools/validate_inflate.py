#!/usr/bin/env python3
"""Validates the DEFLATE algorithm used in Archive/Inflater.swift.

This is a faithful Python mirror of the Swift implementation (same Huffman
construction, same decode loop). It runs against raw DEFLATE streams produced
by zlib at every level and against real compressed ZIP entries.

Usage:
    python Tools/validate_inflate.py [path/to/archive.ipa-or-zip]

When no archive is given (or the path does not exist), the real-entry check
uses a ZIP built on the fly, so the script runs on any machine.
It validates the algorithm, not the Swift syntax.
"""

import io
import os
import random
import sys
import zipfile
import zlib


class BitReader:
    def __init__(self, data):
        self.data = data
        self.byte = 0
        self.bit_pos = 0

    def bit(self):
        if self.byte >= len(self.data):
            raise ValueError("unexpected end of data")
        value = (self.data[self.byte] >> self.bit_pos) & 1
        self.bit_pos += 1
        if self.bit_pos == 8:
            self.bit_pos = 0
            self.byte += 1
        return value

    def bits(self, count):
        value = 0
        for index in range(count):
            value |= self.bit() << index
        return value

    def align(self):
        if self.bit_pos:
            self.bit_pos = 0
            self.byte += 1


class Huffman:
    def __init__(self, lengths):
        self.counts = [0] * 16
        for length in lengths:
            if length > 0:
                self.counts[length] += 1
        left = 1
        for length in range(1, 16):
            left <<= 1
            left -= self.counts[length]
            if left < 0:
                raise ValueError("over-subscribed Huffman tree")
        offsets = [0] * 16
        for length in range(1, 15):
            offsets[length + 1] = offsets[length] + self.counts[length]
        self.symbols = [0] * sum(1 for length in lengths if length > 0)
        for symbol, length in enumerate(lengths):
            if length > 0:
                self.symbols[offsets[length]] = symbol
                offsets[length] += 1

    def decode(self, reader):
        code = 0
        first = 0
        index = 0
        for length in range(1, 16):
            code |= reader.bit()
            count = self.counts[length]
            if code - count < first:
                return self.symbols[index + (code - first)]
            index += count
            first = (first + count) << 1
            code <<= 1
        raise ValueError("invalid Huffman code")


LENGTH_BASE = [3,4,5,6,7,8,9,10,11,13,15,17,19,23,27,31,35,43,51,59,67,83,99,115,131,163,195,227,258]
LENGTH_EXTRA = [0,0,0,0,0,0,0,0,1,1,1,1,2,2,2,2,3,3,3,3,4,4,4,4,5,5,5,5,0]
DIST_BASE = [1,2,3,4,5,7,9,13,17,25,33,49,65,97,129,193,257,385,513,769,1025,1537,2049,3073,4097,6145,8193,12289,16385,24577]
DIST_EXTRA = [0,0,0,0,1,1,2,2,3,3,4,4,5,5,6,6,7,7,8,8,9,9,10,10,11,11,12,12,13,13]


def inflate_block(reader, literal, distance, output):
    while True:
        symbol = literal.decode(reader)
        if symbol < 256:
            output.append(symbol)
        elif symbol == 256:
            return
        else:
            index = symbol - 257
            if index >= len(LENGTH_BASE):
                raise ValueError("bad length symbol")
            length = LENGTH_BASE[index] + reader.bits(LENGTH_EXTRA[index])
            distance_symbol = distance.decode(reader)
            if distance_symbol >= len(DIST_BASE):
                raise ValueError("bad distance symbol")
            back = DIST_BASE[distance_symbol] + reader.bits(DIST_EXTRA[distance_symbol])
            if back > len(output):
                raise ValueError("distance beyond output")
            start = len(output) - back
            for offset in range(length):
                output.append(output[start + offset])


def inflate_dynamic(reader, output):
    literal_count = reader.bits(5) + 257
    distance_count = reader.bits(5) + 1
    code_length_count = reader.bits(4) + 4
    if literal_count > 286 or distance_count > 30:
        raise ValueError("bad dynamic block counts")
    order = [16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15]
    code_lengths = [0] * 19
    for index in range(code_length_count):
        code_lengths[order[index]] = reader.bits(3)
    code_length_code = Huffman(code_lengths)
    lengths = []
    while len(lengths) < literal_count + distance_count:
        symbol = code_length_code.decode(reader)
        if symbol <= 15:
            lengths.append(symbol)
        elif symbol == 16:
            previous = lengths[-1]
            for _ in range(reader.bits(2) + 3):
                lengths.append(previous)
        elif symbol == 17:
            for _ in range(reader.bits(3) + 3):
                lengths.append(0)
        elif symbol == 18:
            for _ in range(reader.bits(7) + 11):
                lengths.append(0)
        else:
            raise ValueError("bad code length symbol")
        if len(lengths) > literal_count + distance_count:
            raise ValueError("too many code lengths")
    literal = Huffman(lengths[:literal_count])
    distance = Huffman(lengths[literal_count:literal_count + distance_count])
    inflate_block(reader, literal, distance, output)


def inflate(data, expected=None):
    reader = BitReader(data)
    output = []
    final = False
    while not final:
        final = reader.bit() == 1
        block_type = reader.bits(2)
        if block_type == 0:
            reader.align()
            length = reader.bits(16)
            inverse = reader.bits(16)
            if length != (~inverse & 0xFFFF):
                raise ValueError("stored block length mismatch")
            for _ in range(length):
                output.append(reader.bits(8))
        elif block_type == 1:
            lengths = [0] * 288
            for symbol in range(0, 144): lengths[symbol] = 8
            for symbol in range(144, 256): lengths[symbol] = 9
            for symbol in range(256, 280): lengths[symbol] = 7
            for symbol in range(280, 288): lengths[symbol] = 8
            inflate_block(reader, Huffman(lengths), Huffman([5] * 30), output)
        elif block_type == 2:
            inflate_dynamic(reader, output)
        else:
            raise ValueError("invalid block type")
    if expected is not None and len(output) != expected:
        raise ValueError("size mismatch %d != %d" % (len(output), expected))
    return bytes(output)


def raw_deflate(data, level):
    compressor = zlib.compressobj(level, zlib.DEFLATED, -15)
    return compressor.compress(data) + compressor.flush()


def main():
    random.seed(42)
    samples = [
        b"",
        b"A",
        b"hello world" * 100,
        bytes(random.randrange(256) for _ in range(70000)),
        b"manga page " * 5000,
        (b"<html><body><p>chapter 1</p></body></html>" * 3000),
    ]
    tested = 0
    for level in range(0, 10):
        for sample in samples:
            compressed = raw_deflate(sample, level)
            if not compressed:
                continue
            result = inflate(compressed, expected=len(sample) or None)
            assert result == sample, f"mismatch level={level} len={len(sample)}"
            tested += 1

    # Real-world deflate streams: entries from a supplied IPA/ZIP when one is
    # given, otherwise from a ZIP assembled here (same code path as a CBZ).
    archive_path = sys.argv[1] if len(sys.argv) > 1 else None
    if archive_path and os.path.exists(archive_path):
        archive_file = open(archive_path, "rb")
        archive = zipfile.ZipFile(archive_file)
        names = archive.namelist()
    else:
        if archive_path:
            print(f"note: {archive_path} not found, using a generated ZIP instead")
        buffer = io.BytesIO()
        with zipfile.ZipFile(buffer, "w", zipfile.ZIP_DEFLATED) as builder:
            builder.writestr("chapter/page-001.txt", b"<html><body>page one</body></html>" * 400)
            builder.writestr("chapter/page-002.css", b"body { color: #111; }" * 900)
            builder.writestr("chapter/page-003.json", ('{"title": "chapter", "pages": 3}' * 300).encode())
        buffer.seek(0)
        archive_file = buffer
        archive = zipfile.ZipFile(archive_file)
        names = archive.namelist()

    with archive:
        for name in names:
            info = archive.getinfo(name)
            if info.compress_type != zipfile.ZIP_DEFLATED or info.file_size == 0:
                continue
            archive_file.seek(info.header_offset)
            header = archive_file.read(30)
            name_len = int.from_bytes(header[26:28], "little")
            extra_len = int.from_bytes(header[28:30], "little")
            archive_file.seek(info.header_offset + 30 + name_len + extra_len)
            compressed = archive_file.read(info.compress_size)
            expected = archive.read(name)
            result = inflate(compressed, expected=len(expected))
            assert result == expected, f"real entry mismatch: {name}"
            tested += 1

    print(f"OK: {tested} DEFLATE streams inflated correctly (zlib levels 0-9 + real ZIP entries)")


if __name__ == "__main__":
    main()
