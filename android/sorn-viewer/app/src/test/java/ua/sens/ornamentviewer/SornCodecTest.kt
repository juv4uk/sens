package ua.sens.ornamentviewer

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class SornCodecTest {
    private fun hex(value: String) = value.chunked(2).map { it.toInt(16).toByte() }.toByteArray()

    @Test fun decodesEmptySornV1() {
        val document = SornCodec.decode(hex("534f524e01000000000000001200000008"))
        assertTrue(document.source.isEmpty())
        assertEquals(18, document.tritCount)
        assertEquals(12, document.side)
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
