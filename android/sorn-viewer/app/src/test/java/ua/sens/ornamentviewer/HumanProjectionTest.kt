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
