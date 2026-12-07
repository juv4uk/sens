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

    @Test fun englishUsesAsciiD7AndDoesNotInventDomainTranslations() {
        assertEquals("A", HumanProjection.render(words("1000001"), HumanSurface.EN).text)
        val unknownDomain = HumanProjection.render(words("0011"), HumanSurface.EN)
        assertTrue(unknownDomain.text.contains("⟦W4:0011⟧"))
        assertEquals(1, unknownDomain.unresolvedWords)
    }

    @Test fun symbolsUseCanonicalDomainSurfaceAndRejectEmptyCells() {
        assertEquals(":=", HumanProjection.render(words("0011"), HumanSurface.SYM).text)
        val absent = HumanProjection.render(words("0010"), HumanSurface.SYM)
        assertTrue(absent.text.contains("⟦W4:0010⟧"))
        assertEquals(1, absent.unresolvedWords)
    }

    @Test fun unknownDomainWordsAreNeverGuessed() {
        val result = HumanProjection.render(words("10", "111111111", "01"), HumanSurface.UKR)
        assertTrue(result.text.contains("⟦W9:111111111⟧"))
        assertEquals(1, result.unresolvedWords)
    }

    @Test fun d2StructureIsRenderedAsLispPunctuation() {
        val result = HumanProjection.render(words("10", "0011", "00", "0010", "01"), HumanSurface.UKR)
        assertEquals("(визначити функція)", result.text)
    }
}
