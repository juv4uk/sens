package ua.sens.ornamentviewer

import android.graphics.Bitmap
import java.nio.ByteBuffer
import java.nio.ByteOrder

/** SORN v1 is kept as legacy; v2 stores the real T5M source trits directly. */
object SornCodec {
    private const val HEADER_BYTES = 13
    private const val LEGACY_HEADER_TRITS = 18
    private const val LEGACY_TRITS_PER_BYTE = 6
    private const val MAX_SIDE = 4096
    private const val MAX_FILE_BYTES = 64 * 1024 * 1024
    private const val MAX_TRITS = 200_000_000L

    data class Document(val source: ByteArray, val trits: IntArray, val side: Int) {
        val sourceBytes: Int get() = source.size
        val tritCount: Int get() = trits.size
    }

    fun isPng(file: ByteArray): Boolean = SornPngCodec.isPng(file)

    fun isSorn(file: ByteArray): Boolean =
        file.size >= 4 && file[0] == 'S'.code.toByte() &&
            file[1] == 'O'.code.toByte() && file[2] == 'R'.code.toByte() &&
            file[3] == 'N'.code.toByte()

    fun decodeT5m(source: ByteArray): Document {
        val trits = T5mCodec.decodeBytes(source)
        return Document(source.copyOf(), trits, calculateSide(trits.size))
    }

    fun encodeT5m(source: ByteArray): ByteArray {
        val trits = T5mCodec.decodeBytes(source)
        val packed = packTrits(trits)
        val output = ByteBuffer.allocate(HEADER_BYTES + packed.size).order(ByteOrder.BIG_ENDIAN)
        output.put(byteArrayOf('S'.code.toByte(), 'O'.code.toByte(), 'R'.code.toByte(), 'N'.code.toByte()))
        output.put(2)
        output.putLong(trits.size.toLong())
        output.put(packed)
        return output.array()
    }

    fun decode(file: ByteArray): Document {
        require(file.size in HEADER_BYTES..MAX_FILE_BYTES) { "Неприпустимий розмір SORN-файла" }
        require(isSorn(file)) { "Це не файл SORN" }
        return when (file[4].toInt() and 0xff) {
            1 -> decodeLegacyV1(file)
            2 -> decodeT5mV2(file)
            else -> throw IllegalArgumentException("Непідтримувана версія SORN")
        }
    }

    private fun decodeT5mV2(file: ByteArray): Document {
        val countLong = ByteBuffer.wrap(file, 5, 8).order(ByteOrder.BIG_ENDIAN).long
        require(countLong in 4L..MAX_TRITS) { "Некоректна кількість T5M тритів" }
        val count = countLong.toInt()
        require(file.size == HEADER_BYTES + (count + 4) / 5) {
            "Розмір SORN v2 не відповідає кількості тритів"
        }
        val trits = unpackTrits(file, count)
        T5mCodec.validate(trits)
        return Document(T5mCodec.encodeBytes(trits), trits, calculateSide(count))
    }

    private fun decodeLegacyV1(file: ByteArray): Document {
        val countLong = ByteBuffer.wrap(file, 5, 8).order(ByteOrder.BIG_ENDIAN).long
        require(countLong in LEGACY_HEADER_TRITS.toLong()..MAX_TRITS) {
            "Некоректна кількість тритів SORN v1"
        }
        val count = countLong.toInt()
        require(file.size == HEADER_BYTES + (count + 4) / 5) {
            "Розмір SORN v1 не відповідає заголовку"
        }
        val trits = unpackTrits(file, count)
        var sourceLength = 0L
        for (i in 0 until LEGACY_HEADER_TRITS) sourceLength = sourceLength * 3L + trits[i]
        require(sourceLength <= Int.MAX_VALUE.toLong()) { "Завеликий початковий файл" }
        require(countLong == LEGACY_HEADER_TRITS + sourceLength * LEGACY_TRITS_PER_BYTE) {
            "Довжина потоку тритів SORN v1 не відповідає заголовку"
        }
        val source = ByteArray(sourceLength.toInt())
        var cursor = LEGACY_HEADER_TRITS
        for (i in source.indices) {
            var value = 0
            repeat(LEGACY_TRITS_PER_BYTE) { value = value * 3 + trits[cursor++] }
            require(value <= 255) { "Недопустиме значення байта у SORN v1" }
            source[i] = value.toByte()
        }
        return Document(source, trits, calculateSide(count))
    }

    private fun unpackTrits(file: ByteArray, count: Int): IntArray {
        val trits = IntArray(count)
        var output = 0
        for (i in HEADER_BYTES until file.size) {
            val packed = file[i].toInt() and 0xff
            require(packed <= 242) { "Пошкоджений блок тритів SORN" }
            var value = packed
            val group = IntArray(5)
            for (j in 4 downTo 0) {
                group[j] = value % 3
                value /= 3
            }
            for (digit in group) {
                if (output < count) trits[output++] = digit
                else require(digit == 2) { "Некоректне доповнення останнього байта SORN" }
            }
        }
        return trits
    }

    private fun packTrits(trits: IntArray): ByteArray {
        val packed = ByteArray((trits.size + 4) / 5)
        for (group in packed.indices) {
            var value = 0
            for (digit in 0 until 5) {
                val index = group * 5 + digit
                value = value * 3 + if (index < trits.size) trits[index] else 2
            }
            packed[group] = value.toByte()
        }
        return packed
    }

    fun decodePng(file: ByteArray): Document = SornPngCodec.decode(file)

    fun render(document: Document): Bitmap {
        val raster = SornRasterRenderer.render(document.trits)
        return Bitmap.createBitmap(raster.pixels, raster.side, raster.side, Bitmap.Config.ARGB_8888)
    }

    internal fun calculateSide(count: Int): Int {
        require(count > 0) { "Порожній потік тритів" }
        var n = 1L
        while (n * (n + 1L) / 2L < count) n++
        val side = n * 2L
        require(side <= MAX_SIDE) { "Зображення завелике для перегляду на телефоні" }
        return side.toInt()
    }
}
