package io.github.trisanghy.einknav.epd

import java.io.ByteArrayOutputStream
import java.util.UUID

/**
 * EPD-nRF5 BLE Protocol & 1-bit B&W RLE v1.6 Codec
 * Byte-for-byte compatible with tsl0922/EPD-nRF5 and ptrinh/nRF5-ePaper (NRF_EPD_xxxx).
 */
object EpdCodec {
    val SERVICE_UUID: UUID = UUID.fromString("62750001-d828-918d-fb46-b6c11c675aec")
    val CHAR_UUID: UUID = UUID.fromString("62750002-d828-918d-fb46-b6c11c675aec")
    val APP_VER_UUID: UUID = UUID.fromString("62750003-d828-918d-fb46-b6c11c675aec")
    val CCCD_UUID: UUID = UUID.fromString("00002902-0000-1000-8000-00805f9b34fb")

    const val CMD_INIT: Byte = 0x01
    const val CMD_CLEAR: Byte = 0x02
    const val CMD_SEND_CMD: Byte = 0x03
    const val CMD_SEND_DATA: Byte = 0x04
    const val CMD_REFRESH: Byte = 0x05
    const val CMD_SLEEP: Byte = 0x06
    const val CMD_SET_TIME: Byte = 0x20
    const val CMD_WRITE_IMG: Byte = 0x30

    data class PacketBatch(
        val packets: List<ByteArray>,
        val rawBytes: Int,
        val wireBytes: Int,
        val usedRle: Boolean
    )

    /**
     * Pack ARGB_8888 pixels (250x128) into dual 1-bit MSB-first BWR planes with optional rotation.
     * BW plane: 0 = Black, 1 = White/Not-Black.
     * RED plane: 0 = Red, 1 = Not-Red (SSD1680 BWR active-low polarity).
     */
    fun packArgbToBwrPlanes(
        pixels: IntArray,
        width: Int,
        height: Int,
        rotationDeg: Int = 90
    ): Pair<ByteArray, ByteArray> {
        val rot = ((rotationDeg % 360) + 360) % 360
        val outW = if (rot == 90 || rot == 270) height else width
        val outH = if (rot == 90 || rot == 270) width else height
        val byteWidth = (outW + 7) / 8
        val bwOut = ByteArray(byteWidth * outH) { 0xFF.toByte() }
        val redOut = ByteArray(byteWidth * outH) { 0xFF.toByte() }

        for (y in 0 until height) {
            for (x in 0 until width) {
                val argb = pixels[y * width + x]
                val r = (argb ushr 16) and 0xFF
                val g = (argb ushr 8) and 0xFF
                val b = argb and 0xFF
                val isRed = r > 130 && g < 90 && b < 90
                val lum = (r * 77 + g * 150 + b * 29) ushr 8
                val isBlack = !isRed && lum < 140
                if (isRed || isBlack) {
                    val nx: Int
                    val ny: Int
                    when (rot) {
                        90 -> { nx = height - 1 - y; ny = x }
                        180 -> { nx = width - 1 - x; ny = height - 1 - y }
                        270 -> { nx = y; ny = width - 1 - x }
                        else -> { nx = x; ny = y }
                    }
                    val byteIdx = ny * byteWidth + (nx ushr 3)
                    val clearMask = (1 shl (7 - (nx and 7))).inv()
                    if (isRed) {
                        redOut[byteIdx] = (redOut[byteIdx].toInt() and clearMask).toByte()
                    } else {
                        bwOut[byteIdx] = (bwOut[byteIdx].toInt() and clearMask).toByte()
                    }
                }
            }
        }
        return bwOut to redOut
    }

    /**
     * Pack ARGB_8888 pixels (250x128) into 1-bit MSB-first B&W plane with optional rotation.
     * 1 = White, 0 = Black. Always strictly 1-bit (hard threshold, no grayscale).
     */
    fun packArgbTo1BitBw(
        pixels: IntArray,
        width: Int,
        height: Int,
        rotationDeg: Int = 90
    ): ByteArray {
        val rot = ((rotationDeg % 360) + 360) % 360
        val outW = if (rot == 90 || rot == 270) height else width
        val outH = if (rot == 90 || rot == 270) width else height
        val byteWidth = (outW + 7) / 8
        val out = ByteArray(byteWidth * outH)

        for (y in 0 until height) {
            for (x in 0 until width) {
                val argb = pixels[y * width + x]
                val r = (argb ushr 16) and 0xFF
                val g = (argb ushr 8) and 0xFF
                val b = argb and 0xFF
                val isRedInk = r > 130 && g < 90 && b < 90
                val lum = if (isRedInk) 0 else (r * 77 + g * 150 + b * 29) ushr 8
                if (lum >= 140) {
                    val nx: Int
                    val ny: Int
                    when (rot) {
                        90 -> {
                            nx = height - 1 - y
                            ny = x
                        }
                        180 -> {
                            nx = width - 1 - x
                            ny = height - 1 - y
                        }
                        270 -> {
                            nx = y
                            ny = width - 1 - x
                        }
                        else -> {
                            nx = x
                            ny = y
                        }
                    }
                    val byteIdx = ny * byteWidth + (nx ushr 3)
                    val bitMask = 1 shl (7 - (nx and 7))
                    out[byteIdx] = (out[byteIdx].toInt() or bitMask).toByte()
                }
            }
        }
        return out
    }

    /**
     * EPD-nRF5 v1.6 PackBits-style RLE compressor.
     */
    fun rleCompress(data: ByteArray, maxLiteralSize: Int = 128): ByteArray {
        val out = ByteArrayOutputStream(data.size)
        var i = 0
        while (i < data.size) {
            var runLen = 1
            while (i + runLen < data.size && runLen < 130 && data[i + runLen] == data[i]) {
                runLen++
            }
            if (runLen >= 3) {
                out.write(0x80 or (runLen - 3))
                out.write(data[i].toInt() and 0xFF)
                i += runLen
            } else {
                val literalStart = i
                var literalLen = 0
                while (i < data.size && literalLen < maxLiteralSize) {
                    if (i + 2 < data.size && data[i] == data[i + 1] && data[i] == data[i + 2]) {
                        break
                    }
                    literalLen++
                    i++
                }
                out.write(literalLen - 1)
                out.write(data, literalStart, literalLen)
            }
        }
        return out.toByteArray()
    }

    fun rleDecompress(encoded: ByteArray): ByteArray {
        val out = ByteArrayOutputStream(encoded.size * 2)
        var i = 0
        while (i < encoded.size) {
            val ctrl = encoded[i++].toInt() and 0xFF
            if ((ctrl and 0x80) != 0) {
                val count = (ctrl and 0x7F) + 3
                val v = encoded[i++].toInt() and 0xFF
                repeat(count) { out.write(v) }
            } else {
                val count = ctrl + 1
                out.write(encoded, i, count)
                i += count
            }
        }
        return out.toByteArray()
    }

    /**
     * Split RLE stream at code boundaries so every BLE packet decodes standalone.
     */
    fun rleCompressMtu(data: ByteArray, maxChunkSize: Int): List<ByteArray> {
        val maxLit = minOf(maxOf(maxChunkSize - 1, 1), 128)
        val compressed = rleCompress(data, maxLit)
        val chunks = mutableListOf<ByteArray>()
        var i = 0
        var start = 0
        while (i < compressed.size) {
            val ctrl = compressed[i].toInt() and 0xFF
            val codeLen = if ((ctrl and 0x80) != 0) 2 else ctrl + 2
            if (i - start + codeLen > maxChunkSize && i > start) {
                chunks.add(compressed.copyOfRange(start, i))
                start = i
            }
            i += codeLen
        }
        if (i > start) {
            chunks.add(compressed.copyOfRange(start, i))
        }
        return chunks
    }

    fun buildWriteImagePackets(
        bwPlane: ByteArray,
        mtu: Int = 244,
        rleSupport: Boolean = false,
        isBlack: Boolean = true
    ): PacketBatch {
        val maxChunk = maxOf(mtu - 2, 18)
        val rleChunks = if (rleSupport) rleCompressMtu(bwPlane, maxChunk) else emptyList()
        val rleSize = if (rleSupport) rleChunks.sumOf { it.size } else Int.MAX_VALUE
        val useRle = rleSupport && rleSize < bwPlane.size

        val chunks: List<ByteArray> = if (useRle) {
            rleChunks
        } else {
            val list = mutableListOf<ByteArray>()
            var off = 0
            while (off < bwPlane.size) {
                val end = minOf(off + maxChunk, bwPlane.size)
                list.add(bwPlane.copyOfRange(off, end))
                off = end
            }
            list
        }

        // Exact official tsl0922/EPD-nRF5 protocol:
        // - RLE firmware (mtu=... rle=1): BIT0=0(BW)/1(RED), BIT1=begin(0x02), BIT2=rle(0x04)
        // - Pre-RLE firmware (e.g. NRF_EPD_AAF3): low nibble 0x0F(BW)/0x00(RED), high nibble 0x00(begin)/0xF0(cont)
        val packets = chunks.mapIndexed { idx, chunk ->
            val flags = if (rleSupport) {
                (if (isBlack) 0x00 else 0x01) or (if (idx == 0) 0x02 else 0x00) or (if (useRle) 0x04 else 0x00)
            } else {
                (if (isBlack) 0x0F else 0x00) or (if (idx == 0) 0x00 else 0xF0)
            }
            ByteArray(2 + chunk.size).apply {
                this[0] = CMD_WRITE_IMG
                this[1] = flags.toByte()
                System.arraycopy(chunk, 0, this, 2, chunk.size)
            }
        }

        return PacketBatch(
            packets = packets,
            rawBytes = bwPlane.size,
            wireBytes = packets.sumOf { it.size },
            usedRle = useRle
        )
    }

    /**
     * Split a raw byte plane into CMD_SEND_DATA (0x04) packets fitting inside ATT MTU.
     */
    fun buildRawSendDataPackets(data: ByteArray, mtu: Int = 244): List<ByteArray> {
        val maxChunk = maxOf(mtu - 1, 19)
        val packets = mutableListOf<ByteArray>()
        var off = 0
        while (off < data.size) {
            val end = minOf(off + maxChunk, data.size)
            val len = end - off
            val pkt = ByteArray(1 + len)
            pkt[0] = CMD_SEND_DATA
            System.arraycopy(data, off, pkt, 1, len)
            packets.add(pkt)
            off = end
        }
        return packets
    }
}
