package ua.sens.ornamentviewer
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
class SensProjectionTest {
 @Test fun splitsWordsWithoutLosingSeparatorsOrPositions() {
  val d=SensProjectionData.from(intArrayOf(1,0,2,0,0,1,2,1))
  assertEquals(3,d.wordCount); assertEquals("10",d.words[0].bits); assertEquals(0,d.words[0].startTrit)
  assertEquals("001",d.words[1].bits); assertEquals(3,d.words[1].startTrit)
  assertEquals("1",d.words[2].bits); assertEquals(7,d.words[2].startTrit); assertEquals(2,d.separatorCount)
 }
 @Test fun reportsExactTritCountsAndPhysicalBaseThreeGroups() {
  val d=SensProjectionData.from(intArrayOf(1,0,2,0,0,1,2,1))
  assertEquals(3,d.zeroCount); assertEquals(3,d.oneCount); assertEquals(2,d.separatorCount)
  assertEquals(listOf(99,152),d.packedGroups); assertEquals(8,d.tritCount)
 }
 @Test fun firstWordIsTheActualOpeningToken() {
  val d=SensProjectionData.from(intArrayOf(1,0,2,0))
  assertEquals("10",d.words.first().bits); assertTrue(d.words.first().startTrit==0)
 }
 @Test(expected=IllegalArgumentException::class) fun rejectsEmptyWords() {
  SensProjectionData.from(intArrayOf(1,0,2,2,1))
 }
}
