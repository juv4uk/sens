package ua.sens.ornamentviewer

import java.io.ByteArrayOutputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.zip.CRC32
import java.util.zip.Deflater
import java.util.zip.DeflaterOutputStream
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class SornCodecTest {

    private fun base3(value: Int, width: Int): List<Int> {
        var remaining = value
        val digits = MutableList(width) { 0 }
        for (index in width - 1 downTo 0) {
            digits[index] = remaining % 3
            remaining /= 3
        }
        return digits
    }

    private fun pngChunk(type: String, body: ByteArray): ByteArray {
        val typeBytes = type.toByteArray(Charsets.US_ASCII)
        val crc = CRC32().apply {
            update(typeBytes)
            update(body)
        }.value
        return ByteArrayOutputStream().also { output ->
            output.write(ByteBuffer.allocate(4).putInt(body.size).array())
            output.write(typeBytes)
            output.write(body)
            output.write(ByteBuffer.allocate(4).putInt(crc.toInt()).array())
        }.toByteArray()
    }

    private fun fixturePng(
        source: ByteArray,
        corruptMirror: Boolean = false,
        corruptPadding: Boolean = false,
        corruptPalette: Boolean = false,
        addMetadata: Boolean = false,
        badFilter: Boolean = false
    ): ByteArray {
        val trits = mutableListOf<Int>()
        trits += base3(source.size, 18)
        source.forEach { byte -> trits += base3(byte.toInt() and 0xff, 6) }

        var rows = 1
        while (rows * (rows + 1) / 2 < trits.size) rows++
        val side = rows * 2
        val pixels = ByteArray(side * side * 3) { 0xff.toByte() }

        fun setPixel(x: Int, y: Int, trit: Int) {
            val colors = arrayOf(
                byteArrayOf(23, 23, 23),
                byteArrayOf(215.toByte(), 25, 32),
                byteArrayOf(0xff.toByte(), 0xff.toByte(), 0xff.toByte())
            )
            val color = colors[trit]
            val offset = (y * side + x) * 3
            pixels[offset] = color[0]
            pixels[offset + 1] = color[1]
            pixels[offset + 2] = color[2]
        }

        for (row in 0 until rows) {
            for (column in 0..row) {
                val index = row * (row + 1) / 2 + column
                val trit = when {
                    index < trits.size -> trits[index]
                    corruptPadding && index == trits.size -> 0
                    else -> 2
                }
                val x = rows + row
                val y = rows + column
                val dx = 2 * x + 1 - side
                val dy = 2 * y + 1 - side
                val orbit = mutableSetOf<Pair<Int, Int>>()
                for (sx in intArrayOf(-1, 1)) {
                    for (sy in intArrayOf(-1, 1)) {
                        orbit += ((side - 1 + sx * dx) / 2) to ((side - 1 + sy * dy) / 2)
                        orbit += ((side - 1 + sx * dy) / 2) to ((side - 1 + sy * dx) / 2)
                    }
                }
                orbit.forEach { (px, py) -> setPixel(px, py, trit) }
            }
        }

        if (corruptMirror) {
            val n = rows
            val offset = ((n - 1) * side + n - 1) * 3
            pixels[offset] = 0xff.toByte()
            pixels[offset + 1] = 0xff.toByte()
            pixels[offset + 2] = 0xff.toByte()
        }
        if (corruptPalette) {
            pixels[0] = 0
        }

        val raw = ByteArrayOutputStream()
        for (row in 0 until side) {
            raw.write(if (badFilter && row == 0) 1 else 0)
            raw.write(pixels, row * side * 3, side * 3)
        }
        val deflater = Deflater(9)
        val compressed = ByteArrayOutputStream()
        try {
            DeflaterOutputStream(compressed, deflater).use { it.write(raw.toByteArray()) }
        } finally {
            deflater.end()
        }

        val ihdr = ByteBuffer.allocate(13).order(ByteOrder.BIG_ENDIAN)
            .putInt(side).putInt(side).put(8).put(2).put(0).put(0).put(0).array()
        val png = ByteArrayOutputStream()
        png.write(byteArrayOf(0x89.toByte(), 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a))
        png.write(pngChunk("IHDR", ihdr))
        png.write(pngChunk("IDAT", compressed.toByteArray()))
        if (addMetadata) png.write(pngChunk("tEXt", "hidden".toByteArray()))
        png.write(pngChunk("IEND", byteArrayOf()))
        return png.toByteArray()
    }

    private fun hex(value: String) = value.chunked(2).map { it.toInt(16).toByte() }.toByteArray()


    @Test fun decodesCanonicalPngAndRestoresOriginalBytes() {
        val source = byteArrayOf(0, -1, 83, 69, 78, 83)
        val document = SornCodec.decodePng(fixturePng(source))
        assertArrayEquals(source, document.source)
        assertEquals(source.size, document.sourceBytes)
        assertEquals(54, document.tritCount)
        assertEquals(20, document.side)
    }

    @Test fun decodesEveryByteValueFromPng() {
        val source = ByteArray(256) { it.toByte() }
        assertArrayEquals(source, SornCodec.decodePng(fixturePng(source)).source)
    }

    @Test(expected = IllegalArgumentException::class)
    fun rejectsPngAncillaryMetadataChunk() {
        SornCodec.decodePng(fixturePng(byteArrayOf(65), addMetadata = true))
    }

    @Test(expected = IllegalArgumentException::class)
    fun rejectsPngTrailingPayload() {
        SornCodec.decodePng(fixturePng(byteArrayOf(65)) + "hidden".toByteArray())
    }

    @Test(expected = IllegalArgumentException::class)
    fun rejectsPngMirrorMismatch() {
        SornCodec.decodePng(fixturePng(byteArrayOf(65), corruptMirror = true))
    }

    @Test(expected = IllegalArgumentException::class)
    fun rejectsPngNonWhiteStructuralPadding() {
        SornCodec.decodePng(fixturePng(byteArrayOf(65), corruptPadding = true))
    }

    @Test(expected = IllegalArgumentException::class)
    fun rejectsPngNonPalettePixel() {
        SornCodec.decodePng(fixturePng(byteArrayOf(65), corruptPalette = true))
    }

    @Test(expected = IllegalArgumentException::class)
    fun rejectsUnsupportedPngFilter() {
        SornCodec.decodePng(fixturePng(byteArrayOf(65), badFilter = true))
    }

    @Test(expected = IllegalArgumentException::class)
    fun rejectsPngCrcMismatch() {
        val png = fixturePng(byteArrayOf(65))
        png[png.lastIndex] = (png.last().toInt() xor 1).toByte()
        SornCodec.decodePng(png)
    }

    @Test fun decodesEmptySornV1() {
        val document = SornCodec.decode(hex("534f524e01000000000000001200000008"))
        assertTrue(document.source.isEmpty())
        assertEquals(18, document.tritCount)
        assertEquals(12, document.side)
    }

    @Test fun renderKeepsEncodedCenterAndPadsUnusedOuterEdgeWithWhite() {
        val document = SornCodec.decode(hex("534f524e01000000000000001200000008"))
        val bitmap = SornCodec.render(document)
        try {
            // The 18 actual zero trits remain black at the center.
            assertEquals(0xFF171717.toInt(), bitmap.getPixel(6, 6))
            // Three unused positions in this 21-slot sector are white at its outer tip.
            assertEquals(0xFFFFFFFF.toInt(), bitmap.getPixel(11, 11))
        } finally {
            bitmap.recycle()
        }
    }

    @Test fun decodesKnownPayloadExactly() {
        val document = SornCodec.decode(hex("534f524e01000000000000003600000036010c1ba9a4d908"))
        assertArrayEquals(byteArrayOf(0, -1, 83, 69, 78, 83), document.source)
        assertEquals(54, document.tritCount)
        assertEquals(20, document.side)
    }

    @Test(expected = IllegalArgumentException::class)
    fun rejectsWrongMagic() {
        SornCodec.decode(hex("0000000001000000000000001200000008"))
    }

    @Test(expected = IllegalArgumentException::class)
    fun rejectsUnsupportedVersion() {
        SornCodec.decode(hex("534f524e02000000000000001200000008"))
    }

    @Test(expected = IllegalArgumentException::class)
    fun rejectsInvalidPackedDigit() {
        SornCodec.decode(hex("534f524e010000000000000012f0000008"))
    }
}
