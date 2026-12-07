package ua.sens.ornamentviewer

import android.graphics.Bitmap
import java.nio.ByteBuffer
import java.nio.ByteOrder

/**
 * SORN v1 reader.
 *
 * File layout: "SORN" + version byte + unsigned 64-bit trit count +
 * base-3 packed trits (five trits per byte, values 0..242).
 */
object SornCodec {
    private const val HEADER_BYTES = 13
    private const val HEADER_TRITS = 18
    private const val TRITS_PER_SOURCE_BYTE = 6
    private const val MAX_SIDE = 4096
    private const val MAX_FILE_BYTES = 64 * 1024 * 1024

    private const val BLACK = 0xFF171717.toInt()
    private const val RED = 0xFFD71920.toInt()
    private const val WHITE = 0xFFFFFFFF.toInt()

    data class Document(
        val source: ByteArray,
        val trits: IntArray,
        val side: Int
    ) {
        val sourceBytes: Int get() = source.size
        val tritCount: Int get() = trits.size
    }

    fun decode(file: ByteArray): Document {
        require(file.size in HEADER_BYTES..MAX_FILE_BYTES) { "Неприпустимий розмір SORN-файлу" }
        require(file[0] == 'S'.code.toByte() && file[1] == 'O'.code.toByte() &&
            file[2] == 'R'.code.toByte() && file[3] == 'N'.code.toByte()) {
            "Це не файл SORN"
        }
        require(file[4].toInt() and 0xff == 1) { "Непідтримувана версія SORN" }

        val countLong = ByteBuffer.wrap(file, 5, 8).order(ByteOrder.BIG_ENDIAN).long
        require(countLong in HEADER_TRITS.toLong()..200_000_000L) { "Некоректна кількість тритів" }
        val count = countLong.toInt()
        val packedSize = (count + 4) / 5
        require(file.size == HEADER_BYTES + packedSize) { "Розмір файла не відповідає заголовку" }

        val trits = IntArray(count)
        var out = 0
        for (i in HEADER_BYTES until file.size) {
            val packed = file[i].toInt() and 0xff
            require(packed <= 242) { "Пошкоджений блок тритів" }
            var value = packed
            val group = IntArray(5)
            for (j in 4 downTo 0) {
                group[j] = value % 3
                value /= 3
            }
            for (digit in group) {
                if (out < count) trits[out++] = digit
                else require(digit == 2) { "Некоректне заповнення останнього байта" }
            }
        }

        var sourceLength = 0L
        for (i in 0 until HEADER_TRITS) sourceLength = sourceLength * 3L + trits[i]
        require(sourceLength <= Int.MAX_VALUE.toLong()) { "Завеликий початковий файл" }
        require(countLong == HEADER_TRITS + sourceLength * TRITS_PER_SOURCE_BYTE) {
            "Довжина потоку тритів не відповідає заголовку"
        }

        val source = ByteArray(sourceLength.toInt())
        var cursor = HEADER_TRITS
        for (i in source.indices) {
            var value = 0
            repeat(TRITS_PER_SOURCE_BYTE) { value = value * 3 + trits[cursor++] }
            require(value <= 255) { "Недопустиме значення байта у тритовому потоці" }
            source[i] = value.toByte()
        }

        val side = calculateSide(count)
        return Document(source, trits, side)
    }

    fun isPng(file: ByteArray): Boolean = SornPngCodec.isPng(file)

    fun decodePng(file: ByteArray): Document = SornPngCodec.decode(file)

    fun render(document: Document): Bitmap {
        val side = document.side
        val pixels = IntArray(side * side) { WHITE }
        val n = side / 2
        var index = 0
        for (row in 0 until n) {
            for (column in 0..row) {
                val color = when (document.trits.getOrNull(index) ?: 2) {
                    0 -> BLACK
                    1 -> RED
                    else -> WHITE
                }
                paintOrbit(pixels, side, n + row, n + column, color)
                index++
            }
        }
        return Bitmap.createBitmap(side, side, Bitmap.Config.ARGB_8888).also {
            it.setPixels(pixels, 0, side, 0, 0, side, side)
        }
    }

    internal fun calculateSide(count: Int): Int {
        var n = 1L
        while (n * (n + 1L) / 2L < count) n++
        val side = n * 2L
        require(side <= MAX_SIDE) { "Зображення завелике для перегляду на телефоні" }
        return side.toInt()
    }

    private fun paintOrbit(pixels: IntArray, side: Int, x: Int, y: Int, color: Int) {
        val dx = 2 * x + 1 - side
        val dy = 2 * y + 1 - side
        val points = HashSet<Long>(8)
        for (sx in intArrayOf(-1, 1)) {
            for (sy in intArrayOf(-1, 1)) {
                points.add(pixelKey((side - 1 + sx * dx) / 2, (side - 1 + sy * dy) / 2, side))
                points.add(pixelKey((side - 1 + sx * dy) / 2, (side - 1 + sy * dx) / 2, side))
            }
        }
        for (key in points) {
            val px = (key ushr 32).toInt()
            val py = key.toInt()
            pixels[py * side + px] = color
        }
    }

    private fun pixelKey(x: Int, y: Int, side: Int): Long {
        require(x in 0 until side && y in 0 until side) { "Координата поза межами полотна" }
        return (x.toLong() shl 32) or (y.toLong() and 0xffffffffL)
    }
}
