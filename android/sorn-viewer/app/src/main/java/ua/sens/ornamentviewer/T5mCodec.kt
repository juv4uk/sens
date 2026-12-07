package ua.sens.ornamentviewer

/** T5M: binary words (0/1) separated by trit 2; Lisp opening word is 10,2. */
internal object T5mCodec {
    fun decodeBytes(source: ByteArray): IntArray {
        require(source.isNotEmpty()) { "Порожній .sens-файл" }
        val expanded = IntArray(source.size * 5)
        var cursor = 0
        for (byte in source) {
            var value = byte.toInt() and 0xff
            require(value <= 242) { "Неканонічний T5M байт поза діапазоном 0..242" }
            for (position in 4 downTo 0) {
                expanded[cursor + position] = value % 3
                value /= 3
            }
            cursor += 5
        }
        var logicalSize = expanded.size
        while (logicalSize > 0 && expanded[logicalSize - 1] == 2) logicalSize--
        require(expanded.size - logicalSize <= 4) {
            "T5M має більше чотирьох кінцевих тритів доповнення"
        }
        return expanded.copyOf(logicalSize).also(::validate)
    }

    fun encodeBytes(trits: IntArray): ByteArray {
        validate(trits)
        val padding = (5 - trits.size % 5) % 5
        val packed = ByteArray((trits.size + padding) / 5)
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

    fun validate(trits: IntArray) {
        require(trits.size >= 4) { "T5M не містить повної початкової форми" }
        require(trits.all { it in 0..2 }) { "Недопустимий трит T5M" }
        require(trits[0] == 1 && trits[1] == 0 && trits[2] == 2) {
            "Програма SENS має починатися з відкривального слова 10 та роздільника 2"
        }
        var wordLength = 0
        for (trit in trits) {
            if (trit == 2) {
                require(wordLength > 0) { "Порожнє або повторне слово-роздільник T5M" }
                wordLength = 0
            } else {
                wordLength++
            }
        }
        require(wordLength > 0) { "T5M закінчується роздільником замість двійкового слова" }
    }
}
