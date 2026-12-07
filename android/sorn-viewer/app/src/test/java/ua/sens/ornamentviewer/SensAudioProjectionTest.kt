package ua.sens.ornamentviewer

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class SensAudioProjectionTest {
    @Test
    fun assignsTenHertzStepsToTheInitialDomainLadder() {
        assertEquals(100, SensAudioEncoder.frequencyForDomain(1)) // D1
        assertEquals(110, SensAudioEncoder.frequencyForDomain(2)) // D2
        assertEquals(120, SensAudioEncoder.frequencyForDomain(3)) // D3
        assertEquals(190, SensAudioEncoder.frequencyForDomain(10)) // D10
        assertEquals(200, SensAudioEncoder.frequencyForDomain(11)) // D11 slot
        assertEquals(210, SensAudioEncoder.frequencyForDomain(12)) // D12
    }

    @Test
    fun continuesTheNumericLadderByDoublingDomainWidth() {
        assertEquals(220, SensAudioEncoder.frequencyForDomain(24)) // D24
        assertEquals(230, SensAudioEncoder.frequencyForDomain(48)) // D48
        assertEquals(240, SensAudioEncoder.frequencyForDomain(96)) // D96
        assertEquals(250, SensAudioEncoder.frequencyForDomain(192)) // D192
    }

    @Test
    fun zeroIsShortOneIsLongAndTwoIsASeparatePause() {
        val segments = SensAudioEncoder.segments(intArrayOf(1, 0, 2, 0, 1)).toList()

        val firstTone = segments[0] as SensAudioEncoder.Segment.Tone
        assertEquals(110, firstTone.frequencyHz) // word "10" is width 2
        assertEquals(1, firstTone.bit)
        assertEquals(SensAudioEncoder.ONE_PULSE_MS, firstTone.durationMs)

        val bitGap = segments[1] as SensAudioEncoder.Segment.Pause
        assertFalse(bitGap.isWordSeparator)
        assertEquals(SensAudioEncoder.BIT_GAP_MS, bitGap.durationMs)

        val secondTone = segments[2] as SensAudioEncoder.Segment.Tone
        assertEquals(0, secondTone.bit)
        assertEquals(SensAudioEncoder.ZERO_PULSE_MS, secondTone.durationMs)

        val separator = segments[3] as SensAudioEncoder.Segment.Pause
        assertTrue(separator.isWordSeparator)
        assertEquals(SensAudioEncoder.WORD_PAUSE_MS, separator.durationMs)

        val nextWordTone = segments[4] as SensAudioEncoder.Segment.Tone
        assertEquals(100, nextWordTone.frequencyHz) // word "0" is width 1
        assertEquals(0, nextWordTone.bit)
    }

    @Test(expected = IllegalArgumentException::class)
    fun rejectsEmptyWordsCreatedByRepeatedSeparators() {
        SensAudioEncoder.segments(intArrayOf(1, 0, 2, 2, 1)).toList()
    }

    @Test(expected = IllegalArgumentException::class)
    fun rejectsDomainWidthsWithoutAnAudioSlot() {
        SensAudioEncoder.frequencyForDomain(13)
    }
}
