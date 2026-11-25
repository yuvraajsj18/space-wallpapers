import Foundation

/// Strictly validates JPEG entropy-coded scan completeness so truncated JPEGs
/// (including files with a trailing EOI `0xFF 0xD9` marker) are deterministically rejected.
enum JPEGIntegrityValidator {
    private struct Component {
        let id: UInt8
        let hFactor: Int
        let vFactor: Int
    }

    private struct HuffmanTable {
        var counts: [Int] // length 16 (bit lengths 1...16)
        var symbols: [UInt8]
        var maxCode: [Int32]
        var valOffset: [Int]

        init(counts: [Int], symbols: [UInt8]) {
            self.counts = counts
            self.symbols = symbols
            self.maxCode = Array(repeating: -1, count: 17)
            self.valOffset = Array(repeating: 0, count: 17)

            var code: Int32 = 0
            var offset = 0
            for bits in 1...16 {
                let count = counts[bits - 1]
                if count > 0 {
                    valOffset[bits] = offset - Int(code)
                    offset += count
                    code += Int32(count)
                    maxCode[bits] = code - 1
                } else {
                    maxCode[bits] = -1
                }
                code <<= 1
            }
        }
    }

    private struct BitReader {
        let bytes: [UInt8]
        var offset: Int
        var bitBuffer: UInt32 = 0
        var bitsInBuffer: Int = 0
        var hitUnexpectedMarker: Bool = false

        init(bytes: [UInt8], offset: Int) {
            self.bytes = bytes
            self.offset = offset
        }

        mutating func resetForRestart() {
            bitBuffer = 0
            bitsInBuffer = 0
        }

        @inline(__always)
        mutating func nextByte() -> UInt8? {
            guard offset < bytes.count else { return nil }
            let b = bytes[offset]
            offset += 1
            if b == 0xFF {
                // Skip fill 0xFF bytes per ITU-T T.81 B.1.1.2
                while offset < bytes.count && bytes[offset] == 0xFF {
                    offset += 1
                }
                guard offset < bytes.count else { return nil }
                let next = bytes[offset]
                if next == 0x00 {
                    offset += 1
                    return 0xFF
                } else {
                    // Encountered a real JPEG marker inside entropy-coded scan.
                    offset -= 1
                    hitUnexpectedMarker = true
                    return nil
                }
            }
            return b
        }

        @inline(__always)
        mutating func readBit() -> Int32? {
            if bitsInBuffer == 0 {
                guard let b = nextByte() else { return nil }
                bitBuffer = UInt32(b)
                bitsInBuffer = 8
            }
            bitsInBuffer -= 1
            return Int32((bitBuffer >> bitsInBuffer) & 1)
        }

        @inline(__always)
        mutating func skipBits(_ count: Int) -> Bool {
            var remaining = count
            while remaining > 0 {
                if bitsInBuffer == 0 {
                    guard let b = nextByte() else { return false }
                    bitBuffer = UInt32(b)
                    bitsInBuffer = 8
                }
                let take = min(remaining, bitsInBuffer)
                bitsInBuffer -= take
                remaining -= take
            }
            return true
        }

        @inline(__always)
        mutating func decodeSymbol(table: HuffmanTable) -> UInt8? {
            var code: Int32 = 0
            for bits in 1...16 {
                guard let bit = readBit() else { return nil }
                code = (code << 1) | bit
                if code <= table.maxCode[bits] {
                    let idx = Int(code) + table.valOffset[bits]
                    guard idx >= 0 && idx < table.symbols.count else { return nil }
                    return table.symbols[idx]
                }
            }
            return nil
        }

        mutating func consumeRestartMarker(expectedIndex: Int) -> Bool {
            resetForRestart()
            while offset < bytes.count && bytes[offset] == 0xFF {
                offset += 1
            }
            guard offset < bytes.count else { return false }
            let expectedMarker = UInt8(0xD0 + (expectedIndex & 7))
            guard bytes[offset] == expectedMarker else { return false }
            offset += 1
            hitUnexpectedMarker = false
            return true
        }
    }

    static func validate(fileURL: URL) throws {
        let data = try Data(contentsOf: fileURL, options: .mappedIfSafe)
        let bytes = [UInt8](data)
        guard bytes.count >= 4, bytes[0] == 0xFF, bytes[1] == 0xD8 else {
            throw WallpaperCacheError.invalidImageData
        }

        var dcTables: [Int: HuffmanTable] = [:]
        var acTables: [Int: HuffmanTable] = [:]
        var width = 0
        var height = 0
        var components: [Component] = []
        var isBaselineSequential = false
        var isProgressive = false
        var restartInterval = 0
        var sawEOI = false
        var sawValidScan = false
        var progressiveCompletedFullSpectral = false

        var pos = 2
        while pos < bytes.count {
            guard bytes[pos] == 0xFF else {
                throw WallpaperCacheError.truncatedImageData
            }
            while pos < bytes.count && bytes[pos] == 0xFF {
                pos += 1
            }
            guard pos < bytes.count else {
                throw WallpaperCacheError.truncatedImageData
            }
            let marker = bytes[pos]
            pos += 1

            if marker == 0xD9 {
                sawEOI = true
                break
            }
            if marker == 0x01 || (marker >= 0xD0 && marker <= 0xD7) {
                continue
            }

            guard pos + 2 <= bytes.count else {
                throw WallpaperCacheError.truncatedImageData
            }
            let segLen = Int(bytes[pos]) << 8 | Int(bytes[pos + 1])
            guard segLen >= 2, pos + segLen <= bytes.count else {
                throw WallpaperCacheError.truncatedImageData
            }
            let segStart = pos + 2
            let segEnd = pos + segLen

            switch marker {
            case 0xC0, 0xC1, 0xC2:
                guard segEnd - segStart >= 6 else { throw WallpaperCacheError.invalidImageData }
                isBaselineSequential = (marker == 0xC0 || marker == 0xC1)
                isProgressive = (marker == 0xC2)
                height = Int(bytes[segStart + 1]) << 8 | Int(bytes[segStart + 2])
                width = Int(bytes[segStart + 3]) << 8 | Int(bytes[segStart + 4])
                let compCount = Int(bytes[segStart + 5])
                guard compCount > 0, segStart + 6 + compCount * 3 <= segEnd else {
                    throw WallpaperCacheError.invalidImageData
                }
                components = []
                for idx in 0..<compCount {
                    let base = segStart + 6 + idx * 3
                    let cid = bytes[base]
                    let hv = bytes[base + 1]
                    let h = Int(hv >> 4)
                    let v = Int(hv & 0x0F)
                    guard h > 0, v > 0 else { throw WallpaperCacheError.invalidImageData }
                    components.append(Component(id: cid, hFactor: h, vFactor: v))
                }

            case 0xDD:
                guard segEnd - segStart >= 2 else { throw WallpaperCacheError.invalidImageData }
                restartInterval = Int(bytes[segStart]) << 8 | Int(bytes[segStart + 1])

            case 0xC4:
                var p = segStart
                while p < segEnd {
                    guard p + 17 <= segEnd else { throw WallpaperCacheError.invalidImageData }
                    let tcTh = bytes[p]
                    let tableClass = Int(tcTh >> 4)
                    let tableID = Int(tcTh & 0x0F)
                    p += 1
                    var counts: [Int] = []
                    counts.reserveCapacity(16)
                    var totalSymbols = 0
                    for _ in 0..<16 {
                        let c = Int(bytes[p])
                        counts.append(c)
                        totalSymbols += c
                        p += 1
                    }
                    guard p + totalSymbols <= segEnd else { throw WallpaperCacheError.invalidImageData }
                    let symbols = Array(bytes[p..<(p + totalSymbols)])
                    p += totalSymbols
                    let table = HuffmanTable(counts: counts, symbols: symbols)
                    if tableClass == 0 {
                        dcTables[tableID] = table
                    } else {
                        acTables[tableID] = table
                    }
                }

            case 0xDA:
                // Start of Scan
                guard segEnd - segStart >= 4, width > 0, height > 0 else {
                    throw WallpaperCacheError.invalidImageData
                }
                let scanCompCount = Int(bytes[segStart])
                guard scanCompCount > 0, segStart + 1 + scanCompCount * 2 + 3 <= segEnd else {
                    throw WallpaperCacheError.invalidImageData
                }

                var scanComponents: [(comp: Component, dcTable: HuffmanTable?, acTable: HuffmanTable?)] = []
                for idx in 0..<scanCompCount {
                    let cid = bytes[segStart + 1 + idx * 2]
                    let tdTa = bytes[segStart + 2 + idx * 2]
                    guard let comp = components.first(where: { $0.id == cid }) else {
                        throw WallpaperCacheError.invalidImageData
                    }
                    let dcID = Int(tdTa >> 4)
                    let acID = Int(tdTa & 0x0F)
                    scanComponents.append((comp, dcTables[dcID], acTables[acID]))
                }

                let spectralEnd = bytes[segStart + 2 + scanCompCount * 2]
                let approxLow = bytes[segStart + 3 + scanCompCount * 2] & 0x0F

                if isBaselineSequential {
                    let maxH = components.map(\.hFactor).max() ?? 1
                    let maxV = components.map(\.vFactor).max() ?? 1
                    let totalMCUs: Int
                    if scanCompCount == 1, let single = scanComponents.first?.comp {
                        let compWidth = (width * single.hFactor + maxH - 1) / maxH
                        let compHeight = (height * single.vFactor + maxV - 1) / maxV
                        totalMCUs = ((compWidth + 7) / 8) * ((compHeight + 7) / 8)
                    } else {
                        let mcuW = maxH * 8
                        let mcuH = maxV * 8
                        totalMCUs = ((width + mcuW - 1) / mcuW) * ((height + mcuH - 1) / mcuH)
                    }

                    var reader = BitReader(bytes: bytes, offset: segEnd)
                    var restartCounter = 0

                    for mcu in 0..<totalMCUs {
                        if restartInterval > 0 && mcu > 0 && (mcu % restartInterval == 0) {
                            guard reader.consumeRestartMarker(expectedIndex: restartCounter) else {
                                throw WallpaperCacheError.truncatedImageData
                            }
                            restartCounter += 1
                        }

                        for entry in scanComponents {
                            guard let dcTable = entry.dcTable, let acTable = entry.acTable else {
                                throw WallpaperCacheError.invalidImageData
                            }
                            let blocks = scanCompCount == 1 ? 1 : (entry.comp.hFactor * entry.comp.vFactor)
                            for _ in 0..<blocks {
                                guard let dcSymbol = reader.decodeSymbol(table: dcTable) else {
                                    throw WallpaperCacheError.truncatedImageData
                                }
                                let dcBits = Int(dcSymbol & 0x0F)
                                if dcBits > 0 {
                                    guard reader.skipBits(dcBits) else {
                                        throw WallpaperCacheError.truncatedImageData
                                    }
                                }

                                var coeff = 1
                                while coeff < 64 {
                                    guard let acSymbol = reader.decodeSymbol(table: acTable) else {
                                        throw WallpaperCacheError.truncatedImageData
                                    }
                                    if acSymbol == 0x00 {
                                        break // EOB
                                    }
                                    let run = Int(acSymbol >> 4)
                                    let size = Int(acSymbol & 0x0F)
                                    if size == 0 {
                                        if run == 15 {
                                            coeff += 16 // ZRL
                                            continue
                                        }
                                        throw WallpaperCacheError.truncatedImageData
                                    }
                                    coeff += run + 1
                                    if coeff > 64 {
                                        throw WallpaperCacheError.truncatedImageData
                                    }
                                    guard reader.skipBits(size) else {
                                        throw WallpaperCacheError.truncatedImageData
                                    }
                                }
                            }
                        }
                    }

                    sawValidScan = true
                    pos = advanceToNextMarker(in: bytes, from: reader.offset)
                    continue
                } else if isProgressive {
                    if spectralEnd == 63 && approxLow == 0 {
                        progressiveCompletedFullSpectral = true
                    }
                    sawValidScan = true
                    pos = advanceToNextMarker(in: bytes, from: segEnd)
                    continue
                } else {
                    sawValidScan = true
                    pos = advanceToNextMarker(in: bytes, from: segEnd)
                    continue
                }

            default:
                break
            }

            pos = segEnd
        }

        guard sawEOI && sawValidScan else {
            throw WallpaperCacheError.truncatedImageData
        }
        if isProgressive && !progressiveCompletedFullSpectral {
            throw WallpaperCacheError.truncatedImageData
        }
    }

    private static func advanceToNextMarker(in bytes: [UInt8], from start: Int) -> Int {
        var idx = start
        while idx < bytes.count {
            if bytes[idx] == 0xFF {
                var nextIdx = idx + 1
                while nextIdx < bytes.count && bytes[nextIdx] == 0xFF {
                    nextIdx += 1
                }
                guard nextIdx < bytes.count else { return bytes.count }
                let nextByte = bytes[nextIdx]
                if nextByte == 0x00 || (nextByte >= 0xD0 && nextByte <= 0xD7) {
                    idx = nextIdx + 1
                    continue
                }
                return idx
            }
            idx += 1
        }
        return bytes.count
    }
}
