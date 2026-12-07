package ua.sens.ornamentviewer

internal enum class SensProjection(val title: String) {
    ORNAMENT("Орнамент"), UK("ук"), UKR_SOURCE("Файл .lisp"), UKR("укр"), SAN("санскрит"), EN("English"), SYM("символи"), WORDS("Слова"), TRITS("Трити"), BYTES("Байти"), OVERVIEW("Огляд"), AUDIO("Звук")
}
internal data class SensWord(val index:Int,val startTrit:Int,val bits:String)
internal data class SensProjectionData(
    val words:List<SensWord>, val zeroCount:Int,val oneCount:Int,
    val separatorCount:Int,val packedGroups:List<Int>,val tritCount:Int
) {
    val bitCount:Int get()=zeroCount+oneCount
    val wordCount:Int get()=words.size
    companion object {
        fun from(trits:IntArray):SensProjectionData {
            require(trits.isNotEmpty() && trits.all { it in 0..2 }) { "Неприпустимий T5M потік" }
            val words=mutableListOf<SensWord>()
            var start=0
            var bits=StringBuilder()
            for(index in trits.indices) when(trits[index]) {
                0 -> bits.append('0')
                1 -> bits.append('1')
                2 -> {
                    require(bits.isNotEmpty()) { "Порожнє слово T5M" }
                    words += SensWord(words.size+1,start,bits.toString())
                    bits=StringBuilder()
                    start=index+1
                }
            }
            require(bits.isNotEmpty()) { "Потік T5M закінчується роздільником" }
            words += SensWord(words.size+1,start,bits.toString())
            val packed=trits.toList().chunked(5).map { group ->
                (group + List(5 - group.size) { 2 }).fold(0) { value,digit -> value*3+digit }
            }
            return SensProjectionData(words,trits.count{it==0},trits.count{it==1},trits.count{it==2},packed,trits.size)
        }
    }
}
