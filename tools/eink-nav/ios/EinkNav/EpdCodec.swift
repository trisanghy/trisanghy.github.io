import Foundation
import CoreBluetooth

enum EpdCodec {
    static let serviceUUID = CBUUID(string: "62750001-d828-918d-fb46-b6c11c675aec")
    static let charUUID = CBUUID(string: "62750002-d828-918d-fb46-b6c11c675aec")
    static let appVerUUID = CBUUID(string: "62750003-d828-918d-fb46-b6c11c675aec")

    static let cmdInit: UInt8 = 0x01
    static let cmdClear: UInt8 = 0x02
    static let cmdSendCmd: UInt8 = 0x03
    static let cmdSendData: UInt8 = 0x04
    static let cmdRefresh: UInt8 = 0x05
    static let cmdSleep: UInt8 = 0x06
    static let cmdSetTime: UInt8 = 0x20
    static let cmdWriteImg: UInt8 = 0x30

    struct PacketBatch {
        let packets: [Data]
        let rawBytes: Int
        let wireBytes: Int
        let usedRle: Bool
    }

    /// Pack RGBA_8888 bytes (250x128) into dual 1-bit MSB-first BWR planes with rotation.
    /// BW plane: 0 = Black, 1 = Not-Black. RED plane: 0 = Red, 1 = Not-Red (SSD1680 BWR polarity).
    static func packRgbaToBwrPlanes(
        rgba: [UInt8],
        width: Int,
        height: Int,
        rotationDeg: Int = 90
    ) -> (bw: Data, red: Data) {
        let rot = ((rotationDeg % 360) + 360) % 360
        let outW = (rot == 90 || rot == 270) ? height : width
        let outH = (rot == 90 || rot == 270) ? width : height
        let byteWidth = (outW + 7) / 8
        var bwOut = [UInt8](repeating: 0xFF, count: byteWidth * outH)
        var redOut = [UInt8](repeating: 0xFF, count: byteWidth * outH)

        for y in 0..<height {
            for x in 0..<width {
                let off = (y * width + x) * 4
                let r = Int(rgba[off])
                let g = Int(rgba[off + 1])
                let b = Int(rgba[off + 2])
                let isRed = (r > 130 && g < 90 && b < 90)
                let lum = (r * 77 + g * 150 + b * 29) >> 8
                let isBlack = !isRed && lum < 145
                if isRed || isBlack {
                    let nx: Int
                    let ny: Int
                    switch rot {
                    case 90: nx = height - 1 - y; ny = x
                    case 180: nx = width - 1 - x; ny = height - 1 - y
                    case 270: nx = y; ny = width - 1 - x
                    default: nx = x; ny = y
                    }
                    let byteIdx = ny * byteWidth + (nx >> 3)
                    let clearMask = ~UInt8(1 << (7 - (nx & 7)))
                    if isRed {
                        redOut[byteIdx] &= clearMask
                    } else {
                        bwOut[byteIdx] &= clearMask
                    }
                }
            }
        }
        return (Data(bwOut), Data(redOut))
    }

    /// Pack 8-bit grayscale CPU buffer (250x128) into 1-bit MSB-first B&W plane with rotation.
    /// 1 = White, 0 = Black. Strict hard threshold (no grayscale/dithering).
    static func packGray8To1BitBw(
        gray: [UInt8],
        width: Int,
        height: Int,
        rotationDeg: Int = 90
    ) -> Data {
        let rot = ((rotationDeg % 360) + 360) % 360
        let outW = (rot == 90 || rot == 270) ? height : width
        let outH = (rot == 90 || rot == 270) ? width : height
        let byteWidth = (outW + 7) / 8
        var out = [UInt8](repeating: 0, count: byteWidth * outH)

        for y in 0..<height {
            for x in 0..<width {
                if gray[y * width + x] >= 145 {
                    let nx: Int
                    let ny: Int
                    switch rot {
                    case 90:
                        nx = height - 1 - y
                        ny = x
                    case 180:
                        nx = width - 1 - x
                        ny = height - 1 - y
                    case 270:
                        nx = y
                        ny = width - 1 - x
                    default:
                        nx = x
                        ny = y
                    }
                    let byteIdx = ny * byteWidth + (nx >> 3)
                    out[byteIdx] |= UInt8(1 << (7 - (nx & 7)))
                }
            }
        }
        return Data(out)
    }

    /// EPD-nRF5 v1.6 PackBits-style RLE compressor.
    static func rleCompress(_ data: Data, maxLiteralSize: Int = 128) -> Data {
        let input = [UInt8](data)
        var out = [UInt8]()
        out.reserveCapacity(input.count)
        var i = 0

        while i < input.count {
            var runLen = 1
            while i + runLen < input.count && runLen < 130 && input[i + runLen] == input[i] {
                runLen += 1
            }
            if runLen >= 3 {
                out.append(UInt8(0x80 | (runLen - 3)))
                out.append(input[i])
                i += runLen
            } else {
                let start = i
                var litLen = 0
                while i < input.count && litLen < maxLiteralSize {
                    if i + 2 < input.count && input[i] == input[i + 1] && input[i] == input[i + 2] {
                        break
                    }
                    litLen += 1
                    i += 1
                }
                out.append(UInt8(litLen - 1))
                out.append(contentsOf: input[start..<(start + litLen)])
            }
        }
        return Data(out)
    }

    static func rleCompressMTU(_ data: Data, maxChunkSize: Int) -> [Data] {
        let maxLit = min(max(maxChunkSize - 1, 1), 128)
        let compressed = [UInt8](rleCompress(data, maxLiteralSize: maxLit))
        var chunks: [Data] = []
        var i = 0
        var start = 0

        while i < compressed.count {
            let ctrl = Int(compressed[i])
            let codeLen = (ctrl & 0x80) != 0 ? 2 : (ctrl + 2)
            if i - start + codeLen > maxChunkSize && i > start {
                chunks.append(Data(compressed[start..<i]))
                start = i
            }
            i += codeLen
        }
        if i > start {
            chunks.append(Data(compressed[start..<i]))
        }
        return chunks
    }

    static func buildWriteImagePackets(
        bwPlane: Data,
        mtu: Int = 185,
        rleSupport: Bool = false,
        isBlack: Bool = true
    ) -> PacketBatch {
        let maxChunk = max(mtu - 2, 18)
        let rleChunks = rleSupport ? rleCompressMTU(bwPlane, maxChunkSize: maxChunk) : []
        let rleTotal = rleSupport ? rleChunks.reduce(0) { $0 + $1.count } : Int.max
        let useRle = rleSupport && rleTotal < bwPlane.count

        let chunks: [Data]
        if useRle {
            chunks = rleChunks
        } else {
            var list: [Data] = []
            var off = 0
            while off < bwPlane.count {
                let end = min(off + maxChunk, bwPlane.count)
                list.append(bwPlane.subdata(in: off..<end))
                off = end
            }
            chunks = list
        }

        // Exact official tsl0922/EPD-nRF5 protocol (pre-RLE & RLE)
        let packets: [Data] = chunks.enumerated().map { idx, chunk in
            let flags: UInt8
            if rleSupport {
                flags = UInt8((isBlack ? 0x00 : 0x01) | (idx == 0 ? 0x02 : 0x00) | (useRle ? 0x04 : 0x00))
            } else {
                flags = UInt8((isBlack ? 0x0F : 0x00) | (idx == 0 ? 0x00 : 0xF0))
            }
            var pkt = Data(capacity: 2 + chunk.count)
            pkt.append(cmdWriteImg)
            pkt.append(flags)
            pkt.append(chunk)
            return pkt
        }

        return PacketBatch(
            packets: packets,
            rawBytes: bwPlane.count,
            wireBytes: packets.reduce(0) { $0 + $1.count },
            usedRle: useRle
        )
    }

    static func buildRawSendDataPackets(_ data: Data, mtu: Int = 185) -> [Data] {
        let maxChunk = max(mtu - 1, 19)
        var packets: [Data] = []
        var off = 0
        while off < data.count {
            let end = min(off + maxChunk, data.count)
            var pkt = Data(capacity: 1 + (end - off))
            pkt.append(cmdSendData)
            pkt.append(data.subdata(in: off..<end))
            packets.append(pkt)
            off = end
        }
        return packets
    }
}
