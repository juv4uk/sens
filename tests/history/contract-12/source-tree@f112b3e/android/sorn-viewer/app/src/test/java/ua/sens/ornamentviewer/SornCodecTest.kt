package ua.sens.ornamentviewer

import java.io.ByteArrayOutputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.file.Files
import java.nio.file.Paths
import java.util.zip.CRC32
import java.util.zip.DeflaterOutputStream
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class SornCodecTest {
    private fun source(words: List<String>): ByteArray {
        val trits = mutableListOf<Int>()
        words.forEachIndexed { index, word ->
            require(word.isNotEmpty() && word.all { it == '0' || it == '1' })
            if (index > 0) trits += 2
            word.forEach { trits += if (it == '1') 1 else 0 }
        }
        return T5mCodec.encodeBytes(trits.toIntArray())
    }

    private fun chunk(type: String, body: ByteArray): ByteArray {
        val kind = type.toByteArray(Charsets.US_ASCII)
        val crc = CRC32().apply { update(kind); update(body) }.value
        return ByteArrayOutputStream().also { output ->
            output.write(ByteBuffer.allocate(4).putInt(body.size).array())
            output.write(kind)
            output.write(body)
            output.write(ByteBuffer.allocate(4).putInt(crc.toInt()).array())
        }.toByteArray()
    }

    private fun fixturePng(
        data: ByteArray,
        corruptMirror: Boolean = false,
        corruptPalette: Boolean = false,
        addMetadata: Boolean = false,
        badFilter: Boolean = false
    ): ByteArray {
        val raster = SornRasterRenderer.render(T5mCodec.decodeBytes(data))
        val side = raster.side
        val pixels = raster.pixels.copyOf()
        if (corruptMirror) pixels[(side / 2 - 1) * side + side / 2 - 1] = 0xFFFFFFFF.toInt()
        if (corruptPalette) pixels[0] = 0xFF010203.toInt()
        val raw = ByteArrayOutputStream()
        for (y in 0 until side) {
            raw.write(if (badFilter && y == 0) 1 else 0)
            for (x in 0 until side) {
                val pixel = pixels[y * side + x]
                raw.write((pixel ushr 16) and 0xff)
                raw.write((pixel ushr 8) and 0xff)
                raw.write(pixel and 0xff)
            }
        }
        val compressed = ByteArrayOutputStream()
        DeflaterOutputStream(compressed).use { it.write(raw.toByteArray()) }
        val ihdr = ByteBuffer.allocate(13).order(ByteOrder.BIG_ENDIAN)
            .putInt(side).putInt(side).put(8).put(2).put(0).put(0).put(0).array()
        val output = ByteArrayOutputStream()
        output.write(byteArrayOf(0x89.toByte(), 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a))
        output.write(chunk("IHDR", ihdr))
        output.write(chunk("IDAT", compressed.toByteArray()))
        if (addMetadata) output.write(chunk("tEXt", "not allowed".toByteArray()))
        output.write(chunk("IEND", byteArrayOf()))
        return output.toByteArray()
    }

    @Test fun pngRoundTripStartsWithTheRealProgram() {
        val original = source(listOf("10", "001", "00", "000", "01"))
        val expected = T5mCodec.decodeBytes(original)
        val document = SornCodec.decodePng(SornPngCodec.encode(original))
        assertArrayEquals(original, document.source)
        assertArrayEquals(expected, document.trits)
        assertEquals(1, document.trits[0])
        assertEquals(0, document.trits[1])
        assertEquals(2, document.trits[2])
        val raster = SornRasterRenderer.render(document.trits)
        val n = raster.side / 2
        assertEquals(0xFFD71920.toInt(), raster.pixels[n * raster.side + n])
        assertEquals(0xFF171717.toInt(), raster.pixels[n * raster.side + n + 1])
        assertEquals(0xFFFFFFFF.toInt(), raster.pixels[(n + 1) * raster.side + n + 1])
    }

    @Test fun outerWhiteTwosAreSkippedWhenRestoringTheProgram() {
        val original = source(listOf("10", "001", "00", "000", "01"))
        val document = SornCodec.decodePng(SornPngCodec.encode(original))
        assertTrue(document.trits.last() == 0 || document.trits.last() == 1)
        val capacity = (document.side / 2) * (document.side / 2 + 1) / 2
        assertTrue(capacity > document.tritCount)
        assertEquals(0xFFFFFFFF.toInt(), SornRasterRenderer.render(document.trits).pixels.last())
    }

    @Test fun directSensAndSornV2KeepTheExactPackedBytes() {
        val original = source(listOf("10", "001", "00", "000", "01", "101", "110"))
        val direct = SornCodec.decodeT5m(original)
        assertArrayEquals(original, direct.source)
        val sorn = SornCodec.encodeT5m(original)
        assertEquals(2, sorn[4].toInt())
        assertArrayEquals(original, SornCodec.decode(sorn).source)
        assertArrayEquals(direct.trits, SornCodec.decode(sorn).trits)
    }

    @Test fun legacySornV1RemainsReadable() {
        val document = SornCodec.decode(hex("534f524e01000000000000003600000036010c1ba9a4d908"))
        assertArrayEquals(byteArrayOf(0, -1, 83, 69, 78, 83), document.source)
        assertEquals(54, document.tritCount)
    }

    @Test(expected = IllegalArgumentException::class)
    fun rejectsSourceWithoutOpeningWord10() {
        T5mCodec.validate(intArrayOf(0, 1, 2, 1))
    }

    @Test(expected = IllegalArgumentException::class)
    fun rejectsEmptyT5mWordBetweenSeparators() {
        T5mCodec.validate(intArrayOf(1, 0, 2, 2, 1))
    }

    @Test(expected = IllegalArgumentException::class)
    fun rejectsPngMetadataChunk() {
        SornCodec.decodePng(fixturePng(source(listOf("10", "001", "00")), addMetadata = true))
    }

    @Test(expected = IllegalArgumentException::class)
    fun rejectsPngTrailingPayload() {
        val png = SornPngCodec.encode(source(listOf("10", "001", "00"))) + "hidden".toByteArray()
        SornCodec.decodePng(png)
    }

    @Test(expected = IllegalArgumentException::class)
    fun rejectsPngMirrorMismatch() {
        SornCodec.decodePng(fixturePng(source(listOf("10", "001", "00")), corruptMirror = true))
    }

    @Test(expected = IllegalArgumentException::class)
    fun rejectsPngPixelOutsidePalette() {
        SornCodec.decodePng(fixturePng(source(listOf("10", "001", "00")), corruptPalette = true))
    }

    @Test(expected = IllegalArgumentException::class)
    fun rejectsUnsupportedPngFilter() {
        SornCodec.decodePng(fixturePng(source(listOf("10", "001", "00")), badFilter = true))
    }

    @Test(expected = IllegalArgumentException::class)
    fun rejectsPngCrcMismatch() {
        val png = SornPngCodec.encode(source(listOf("10", "001", "00")))
        png[png.lastIndex] = (png.last().toInt() xor 1).toByte()
        SornCodec.decodePng(png)
    }

    @Test fun generatesReleaseAssetsWhenConfigured() {
        val root = System.getProperty("sorn.repository.root") ?: return
        val out = System.getProperty("sorn.artifacts.dir") ?: return
        val output = Paths.get(out)
        Files.createDirectories(output)
        val samples = listOf(
            "smoke-atom" to Paths.get(root, "examples", "migrated", "smoke-atom.sens"),
            "d7-first-program" to Paths.get(root, "examples", "binary", "d7-first-program.sens"),
            "ukrainian-greeting" to Paths.get(root, "examples", "ukrainian-greeting.sens")
        )
        for ((name, path) in samples) {
            val bytes = Files.readAllBytes(path)
            assertTrue(T5mCodec.decodeBytes(bytes).size >= 4)
            val png = SornPngCodec.encode(bytes)
            val sorn = SornCodec.encodeT5m(bytes)
            assertArrayEquals(bytes, SornCodec.decodePng(png).source)
            assertArrayEquals(bytes, SornCodec.decode(sorn).source)
            Files.write(output.resolve("$name.png"), png)
            Files.write(output.resolve("$name.sorn"), sorn)
        }
    }

    private fun hex(value: String) =
        value.chunked(2).map { it.toInt(16).toByte() }.toByteArray()
}
