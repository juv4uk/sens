package ua.sens.ornamentviewer

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class HumanProjectionTest {
    private fun words(vararg bits: String) = bits.mapIndexed { index, value -> SensWord(index + 1, index, value) }

    @Test fun ukProjectionComesFromOrnamentWords() {
        val result = HumanProjection.render(words("10", "0011", "0001", "01"), HumanSurface.UK)
        assertEquals("(визначитиобчислити)", result.text)
        assertEquals(4, result.mappedWords)
        assertEquals(0, result.unresolvedWords)
    }

    @Test fun ukrProjectionUsesCanonicalUkrNames() {
        val result = HumanProjection.render(words("10", "0010", "01"), HumanSurface.UKR)
        assertEquals("(функція)", result.text)
    }

    @Test fun d7TextProjectionUsesRatifiedKeyboardV2() {
        val result = HumanProjection.render(words("0101100"), HumanSurface.UKR)
        assertEquals("б", result.text)
        val english = HumanProjection.render(words("0101100"), HumanSurface.EN)
        assertEquals(",", english.text)
        val iast = HumanProjection.render(words("0101100"), HumanSurface.SAN)
        assertEquals(",", iast.text)
    }

    @Test fun sanskritUsesCanonicalDomainAndIastKeyboardSurfaces() {
        assertEquals("nirvacana", HumanProjection.render(words("0011"), HumanSurface.SAN).text)
        assertEquals("a", HumanProjection.render(words("1000100"), HumanSurface.SAN).text)
    }

    @Test fun englishUsesCanonicalD1ToD6AndAsciiD7Surfaces() {
        assertEquals("no yes", HumanProjection.render(words("0", "00", "1"), HumanSurface.EN).text)
        assertEquals("quote", HumanProjection.render(words("001"), HumanSurface.EN).text)
        assertEquals("lambda", HumanProjection.render(words("0010"), HumanSurface.EN).text)
        assertEquals("A", HumanProjection.render(words("1000001"), HumanSurface.EN).text)
    }

    @Test fun symbolsUseCanonicalDomainAndD7SurfacesAndRejectEmptyCells() {
        assertEquals("'", HumanProjection.render(words("001"), HumanSurface.SYM).text)
        assertEquals(":=", HumanProjection.render(words("0011"), HumanSurface.SYM).text)
        assertEquals("б", HumanProjection.render(words("0101100"), HumanSurface.SYM).text)
        val absent = HumanProjection.render(words("0010"), HumanSurface.SYM)
        assertTrue(absent.text.contains("⟦W4:0010⟧"))
        assertEquals(1, absent.unresolvedWords)
    }

    @Test fun symbolsMatchCanonicalD1ToD6SurfaceRegistry() {
        assertEquals("()", HumanProjection.render(words("000"), HumanSurface.SYM).text)
        assertEquals("::", HumanProjection.render(words("1011"), HumanSurface.SYM).text)
        assertEquals(0, HumanProjection.render(words("000", "1011"), HumanSurface.SYM).unresolvedWords)
    }

    @Test fun semicolonSymbolsArePreservedAcrossCanonicalTables() {
        assertEquals(":;", HumanProjection.render(words("1010"), HumanSurface.SYM).text)
        assertEquals(";", HumanProjection.render(words("0100100"), HumanSurface.SYM).text)
        assertEquals(";", HumanProjection.render(words("0100100"), HumanSurface.UK).text)
        assertEquals(";", HumanProjection.render(words("0111011"), HumanSurface.EN).text)
        assertEquals("ж", HumanProjection.render(words("0111011"), HumanSurface.SYM).text)
    }

    @Test fun unknownDomainWordsAreNeverGuessed() {
        val result = HumanProjection.render(words("10", "111111111111", "01"), HumanSurface.UKR)
        assertTrue(result.text.contains("⟦W12:111111111111⟧"))
        assertEquals(1, result.unresolvedWords)
    }

    @Test fun d2StructureIsRenderedAsLispPunctuation() {
        val result = HumanProjection.render(words("10", "0011", "00", "0010", "01"), HumanSurface.UKR)
        assertEquals("(визначити функція)", result.text)
    }

    @Test fun canonicalD8AndD9TablesResolveExactWidthWords() {
        assertEquals("символ-за-кодом", HumanProjection.render(words("00000000"), HumanSurface.UKR).text)
        assertEquals("рядок-додати", HumanProjection.render(words("110011110"), HumanSurface.UKR).text)
        assertEquals("string-append", HumanProjection.render(words("110011110"), HumanSurface.EN).text)
        assertEquals("śabda-saṅkalana", HumanProjection.render(words("110011110"), HumanSurface.SAN).text)
    }
}
