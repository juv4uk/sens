package ua.sens.ornamentviewer

internal data class SornRaster(val side: Int, val pixels: IntArray)

internal object SornRasterRenderer {
    private const val BLACK = 0xFF171717.toInt()
    private const val RED = 0xFFD71920.toInt()
    private const val WHITE = 0xFFFFFFFF.toInt()

    fun render(trits: IntArray): SornRaster {
        require(trits.isNotEmpty()) { "Немає тритів для орнаменту" }
        require(trits.all { it in 0..2 }) { "Недопустимий трит орнаменту" }
        val side = SornCodec.calculateSide(trits.size)
        val pixels = IntArray(side * side) { WHITE }
        val n = side / 2
        var index = 0
        for (row in 0 until n) {
            for (column in 0..row) {
                val color = when (trits.getOrNull(index) ?: 2) {
                    0 -> BLACK
                    1 -> RED
                    else -> WHITE
                }
                paintOrbit(pixels, side, n + row, n + column, color)
                index++
            }
        }
        return SornRaster(side, pixels)
    }

    private fun paintOrbit(pixels: IntArray, side: Int, x: Int, y: Int, color: Int) {
        val dx = 2 * x + 1 - side
        val dy = 2 * y + 1 - side
        val positions = HashSet<Int>(8)
        for (sx in intArrayOf(-1, 1)) {
            for (sy in intArrayOf(-1, 1)) {
                positions.add(((side - 1 + sx * dx) / 2) +
                    ((side - 1 + sy * dy) / 2) * side)
                positions.add(((side - 1 + sx * dy) / 2) +
                    ((side - 1 + sy * dx) / 2) * side)
            }
        }
        for (position in positions) pixels[position] = color
    }
}
