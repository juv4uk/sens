package ua.sens.ornamentviewer

import org.junit.Assert.assertEquals
import org.junit.Test

class UkrainianSourceProjectionTest {
    @Test fun preservesCanonicalUkrainianSourceExactly() {
        val source = "(за-умовою (ні (перше ())) (так так))\n"
        val decoded = UkrainianSourceDocument.from("branch.lisp", source.toByteArray(Charsets.UTF_8))
        assertEquals(source, decoded.text)
        assertEquals("branch.lisp", decoded.fileName)
    }

    @Test(expected = IllegalArgumentException::class)
    fun rejectsNonLispFiles() {
        UkrainianSourceDocument.from("branch.sens", "(так)".toByteArray())
    }

    @Test(expected = java.nio.charset.CharacterCodingException::class)
    fun rejectsMalformedUtf8() {
        UkrainianSourceDocument.from("branch.lisp", byteArrayOf(0x28, 0xC3.toByte(), 0x28))
    }

    @Test(expected = IllegalArgumentException::class)
    fun rejectsSourceWithoutOpeningLispParenthesis() {
        UkrainianSourceDocument.from("branch.lisp", "так".toByteArray(Charsets.UTF_8))
    }
}
