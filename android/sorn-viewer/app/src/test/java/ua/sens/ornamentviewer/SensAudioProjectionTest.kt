package ua.sens.ornamentviewer

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class SensAudioProjectionTest {
    private fun bits(width: Int, value: Int): String =
        value.toString(2).padStart(width, '0')

    @Test
    fun d1AndD2UseTheExactFrequenciesFromTheSuppliedTable() {
        assertEquals(108.0, SensAudioEncoder.frequencyForWord("0"), 0.000001)
        assertEquals(112.5, SensAudioEncoder.frequencyForWord("1"), 0.000001)

        assertEquals(121.5, SensAudioEncoder.frequencyForWord("00"), 0.000001)
        assertEquals(129.6, SensAudioEncoder.frequencyForWord("01"), 0.000001)
        assertEquals(135.0, SensAudioEncoder.frequencyForWord("10"), 0.000001)
        assertEquals(144.0, SensAudioEncoder.frequencyForWord("11"), 0.000001)
    }

    @Test
    fun d3AndD4AllocateOneFrequencyPerPossibleValue() {
        val d3 = (0 until 8).map { SensAudioEncoder.frequencyForWord(bits(3, it)) }
        val expectedD3 = doubleArrayOf(151.875, 162.0, 172.8, 180.0, 194.4, 202.5, 216.0, 225.0)
        expectedD3.forEachIndexed { index, expected ->
            assertEquals(expected, d3[index], 0.000001)
        }

        val d4 = (0 until 16).map { SensAudioEncoder.frequencyForWord(bits(4, it)) }
        assertEquals(16, d4.toSet().size)
        assertEquals(243.0, d4.first(), 0.000001)
        assertEquals(576.0, d4.last(), 0.000001)
    }

    @Test
    fun d5KeepsTheRatioTableAndD6OnwardUseTenHertzUniqueSteps() {
        assertEquals(607.5, SensAudioEncoder.frequencyForWord(bits(5, 0)), 0.000001)
        assertEquals(3600.0, SensAudioEncoder.frequencyForWord(bits(5, 31)), 0.000001)

        assertEquals(3888.0, SensAudioEncoder.frequencyForWord(bits(6, 0)), 0.000001)
        assertEquals(3898.0, SensAudioEncoder.frequencyForWord(bits(6, 1)), 0.000001)
        assertEquals(13488.0, SensAudioEncoder.frequencyForWord(bits(10, 0)), 0.000001)
        assertEquals(23718.0, SensAudioEncoder.frequencyForWord(bits(10, 1023)), 0.000001)
    }

    @Test
    fun all2046ValuesAcrossD1ThroughD10HaveDistinctFrequencies() {
        val frequencies = (1..10).flatMap { width ->
            (0 until (1 shl width)).map {
                SensAudioEncoder.frequencyForWord(bits(width, it))
            }
        }

        assertEquals(2046, frequencies.size)
        assertEquals(2046, frequencies.toSet().size)
        assertTrue(frequencies.zipWithNext().all { (left, right) -> right > left })
        assertTrue(frequencies.all { it < SensAudioEncoder.SAMPLE_RATE_HZ / 2.0 })
    }

    @Test
    fun tritTwoProducesSilenceBetweenCompleteWordTones() {
        val segments = SensAudioEncoder.segments(intArrayOf(1, 0, 2, 0, 1)).toList()

        assertEquals(3, segments.size)
        val firstTone = segments[0] as SensAudioEncoder.Segment.Tone
        assertEquals(2, firstTone.domainWidth)
        assertEquals(2, firstTone.value)
        assertEquals(135.0, firstTone.frequencyHz, 0.000001)

        val separator = segments[1] as SensAudioEncoder.Segment.Pause
        assertTrue(separator.isWordSeparator)
        assertEquals(SensAudioEncoder.WORD_PAUSE_MS, separator.durationMs)

        val secondTone = segments[2] as SensAudioEncoder.Segment.Tone
        assertEquals(2, secondTone.domainWidth)
        assertEquals(1, secondTone.value)
        assertEquals(129.6, secondTone.frequencyHz, 0.000001)
    }

    @Test(expected = IllegalArgumentException::class)
    fun rejectsEmptyWordsCreatedByRepeatedSeparators() {
        SensAudioEncoder.segments(intArrayOf(1, 0, 2, 2, 1)).toList()
    }

    @Test(expected = IllegalArgumentException::class)
    fun rejectsWordsWiderThanD10() {
        SensAudioEncoder.frequencyForWord("00000000000")
    }

    @Test(expected = IllegalArgumentException::class)
    fun rejectsNonBinaryWordValues() {
        SensAudioEncoder.frequencyForWord("02")
    }

    @Test
    fun noTrit2IsGivenAnAudioFrequency() {
        // The segment model represents trit 2 as a Pause, not as a Tone.
        val separator = SensAudioEncoder.segments(intArrayOf(1, 0, 2, 1)).toList()[1]
        assertTrue(separator is SensAudioEncoder.Segment.Pause)
        assertTrue(separator is SensAudioEncoder.Segment.Pause)
    }
}
