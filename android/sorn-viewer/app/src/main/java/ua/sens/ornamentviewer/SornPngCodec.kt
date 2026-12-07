package ua.sens.ornamentviewer

import java.io.ByteArrayOutputStream
import java.util.zip.CRC32
import java.util.zip.DataFormatException
import java.util.zip.Inflater

/**
 * Strict decoder for the canonical SENS Ornament RGB PNG profile.
 *
 * Only IHDR, IDAT and IEND are accepted. Metadata chunks and trailing payload
 * are rejected. The trit count is recovered from the 18-trit length header.
 */
internal object SornPngCodec {
    private val PNG_SIGNATURE = byteArrayOf(
        0x89.toByte(), 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A
    )
    private const val MAX_PNG_BYTES = 64 * 1024 * 1024
    private const val MAX_SIDE = 4096
    private const val HEADER_TRITS = 18
    private const val TRITS_PER_SOURCE_BYTE = 6
    private const val RGB_STRIDE_BYTES = 3

    private data class Header(val side: Int, val compressed: ByteArray)

    fun isPng(file: ByteArray): Boolean {
        if (file.size < PNG_SIGNATURE.size) return false
        for (index in PNG_SIGNATURE.indices) {
            if (file[index] != PNG_SIGNATURE[index]) return false
        }
        return true
    }

    fun decode(file: ByteArray): SornCodec.Document {
        require(file.size in (PNG_SIGNATURE.size + 12)..MAX_PNG_BYTES) {
            "Неприпустимий розмір PNG-файла"
        }
        require(isPng(file)) { "Це не PNG-файл" }

        val header = readStrictPng(file)
        val side = header.side
        val stride = side * RGB_STRIDE_BYTES
        val expectedRawSizeLong = side.toLong() * (stride.toLong() + 1L)
        require(expectedRawSizeLong <= MAX_PNG_BYTES.toLong()) {
            "Розпакований PNG перевищує ліміт пам'яті"
        }
        val raw = inflateExactly(header.compressed, expectedRawSizeLong.toInt())
        for (row in 0 until side) {
            val filter = raw[row * (stride + 1)].toInt() and 0xff
            require(filter == 0) { "Підтримується лише канонічний PNG filter 0" }
        }

        val n = side / 2
        val capacityLong = n.toLong() * (n.toLong() + 1L) / 2L
        require(capacityLong >= HEADER_TRITS.toLong()) {
            "Растр замалий для заголовка SORN"
        }
        require(capacityLong <= Int.MAX_VALUE.toLong()) { "Завеликий растр SORN" }

        val trits = IntArray(capacityLong.toInt())
        var index = 0
        for (row in 0 until n) {
            for (column in 0..row) {
                val x = n + row
                val y = n + column
                val trit = readTrit(raw, side, stride, x, y)
                verifyMirrorOrbit(raw, side, stride, x, y, trit)
                trits[index++] = trit
            }
        }

        var sourceLength = 0L
        for (position in 0 until HEADER_TRITS) {
            sourceLength = sourceLength * 3L + trits[position].toLong()
        }
        val expectedTritCount = HEADER_TRITS.toLong() +
            sourceLength * TRITS_PER_SOURCE_BYTE.toLong()
        require(expectedTritCount <= capacityLong) {
            "Довжина з заголовка виходить за межі растра"
        }
        require(expectedTritCount <= Int.MAX_VALUE.toLong()) {
            "Завеликий початковий файл"
        }
        val tritCount = expectedTritCount.toInt()
        require(SornCodec.calculateSide(tritCount) == side) {
            "Розмір PNG не є канонічним для довжини з заголовка"
        }

        for (position in tritCount until trits.size) {
            require(trits[position] == 2) {
                "Неканонічне структурне заповнення після payload"
            }
        }

        val source = ByteArray(sourceLength.toInt())
        var cursor = HEADER_TRITS
        for (byteIndex in source.indices) {
            var value = 0
            repeat(TRITS_PER_SOURCE_BYTE) {
                value = value * 3 + trits[cursor++]
            }
            require(value <= 255) {
                "Недопустиме значення байта у шести тритах"
            }
            source[byteIndex] = value.toByte()
        }

        return SornCodec.Document(source, trits.copyOf(tritCount), side)
    }

    private fun readStrictPng(file: ByteArray): Header {
        var offset = PNG_SIGNATURE.size
        var sawHeader = false
        var sawData = false
        var sawEnd = false
        var side = 0
        val compressed = ByteArrayOutputStream()

        while (offset < file.size) {
            require(file.size - offset >= 12) { "Обрізаний PNG chunk" }
            val lengthLong = readUInt32(file, offset)
            require(lengthLong <= (file.size - offset - 12).toLong()) {
                "Обрізаний PNG chunk"
            }
            val length = lengthLong.toInt()
            val kindOffset = offset + 4
            val bodyOffset = offset + 8
            val crcOffset = bodyOffset + length
            val nextOffset = crcOffset + 4
            val kind = String(file, kindOffset, 4, Charsets.US_ASCII)

            val crc = CRC32()
            crc.update(file, kindOffset, 4 + length)
            require(crc.value == readUInt32(file, crcOffset)) {
                "Неправильний PNG CRC"
            }

            when (kind) {
                "IHDR" -> {
                    require(!sawHeader && offset == PNG_SIGNATURE.size && !sawData) {
                        "Некоректний порядок PNG chunks"
                    }
                    require(length == 13) { "Некоректна довжина PNG IHDR" }
                    val width = readUInt32(file, bodyOffset)
                    val height = readUInt32(file, bodyOffset + 4)
                    val bitDepth = file[bodyOffset + 8].toInt() and 0xff
                    val colorType = file[bodyOffset + 9].toInt() and 0xff
                    val compressionMethod = file[bodyOffset + 10].toInt() and 0xff
                    val filterMethod = file[bodyOffset + 11].toInt() and 0xff
                    val interlaceMethod = file[bodyOffset + 12].toInt() and 0xff

                    require(
                        width >= 2L && width == height && width % 2L == 0L &&
                            width <= MAX_SIDE.toLong()
                    ) { "PNG має мати парні квадратні розміри до 4096 px" }
                    require(
                        bitDepth == 8 && colorType == 2 &&
                            compressionMethod == 0 && filterMethod == 0 &&
                            interlaceMethod == 0
                    ) { "Підтримується лише неінтерлейсований RGB8 PNG" }
                    side = width.toInt()
                    sawHeader = true
                }

                "IDAT" -> {
                    require(sawHeader && !sawEnd) { "IDAT до IHDR або після IEND" }
                    require(compressed.size().toLong() + lengthLong <= MAX_PNG_BYTES.toLong()) {
                        "Стиснений PNG перевищує ліміт"
                    }
                    compressed.write(file, bodyOffset, length)
                    sawData = true
                }

                "IEND" -> {
                    require(sawHeader && sawData && length == 0) {
                        "Некоректний PNG IEND"
                    }
                    sawEnd = true
                }

                else -> {
                    throw IllegalArgumentException(
                        "Заборонений PNG chunk: $kind"
                    )
                }
            }

            offset = nextOffset
            if (sawEnd) {
                require(offset == file.size) { "Зайві байти після PNG IEND" }
                break
            }
        }

        require(sawHeader) { "Відсутній PNG IHDR" }
        require(sawData) { "Відсутній PNG IDAT" }
        require(sawEnd) { "Відсутній PNG IEND" }
        return Header(side, compressed.toByteArray())
    }

    private fun inflateExactly(compressed: ByteArray, expectedSize: Int): ByteArray {
        val inflater = Inflater()
        try {
            inflater.setInput(compressed)
            // One extra byte detects a decompressed stream longer than the raster.
            val output = ByteArray(expectedSize + 1)
            var total = 0
            while (!inflater.finished() && total < output.size) {
                val count = try {
                    inflater.inflate(output, total, output.size - total)
                } catch (failure: DataFormatException) {
                    throw IllegalArgumentException("Пошкоджений zlib-потік PNG", failure)
                }
                if (count > 0) {
                    total += count
                } else if (inflater.needsDictionary()) {
                    throw IllegalArgumentException("PNG zlib потребує словник")
                } else if (inflater.needsInput()) {
                    break
                } else {
                    throw IllegalArgumentException("Не вдалося розпакувати PNG")
                }
            }
            require(inflater.finished()) { "Неповний PNG zlib-потік" }
            require(total == expectedSize) { "Неправильна довжина PNG растра" }
            require(inflater.remaining == 0) { "Зайві дані після PNG zlib-потоку" }
            return output.copyOf(expectedSize)
        } finally {
            inflater.end()
        }
    }

    private fun readTrit(
        raw: ByteArray,
        side: Int,
        stride: Int,
        x: Int,
        y: Int
    ): Int {
        require(x in 0 until side && y in 0 until side) {
            "Координата поза межами PNG"
        }
        val pixelOffset = y * (stride + 1) + 1 + x * RGB_STRIDE_BYTES
        val red = raw[pixelOffset].toInt() and 0xff
        val green = raw[pixelOffset + 1].toInt() and 0xff
        val blue = raw[pixelOffset + 2].toInt() and 0xff
        return when {
            red == 23 && green == 23 && blue == 23 -> 0
            red == 215 && green == 25 && blue == 32 -> 1
            red == 255 && green == 255 && blue == 255 -> 2
            else -> throw IllegalArgumentException(
                "Піксель поза трійковою палітрою SENS"
            )
        }
    }

    private fun verifyMirrorOrbit(
        raw: ByteArray,
        side: Int,
        stride: Int,
        x: Int,
        y: Int,
        expectedTrit: Int
    ) {
        val dx = 2 * x + 1 - side
        val dy = 2 * y + 1 - side
        for (sx in intArrayOf(-1, 1)) {
            for (sy in intArrayOf(-1, 1)) {
                val firstX = (side - 1 + sx * dx) / 2
                val firstY = (side - 1 + sy * dy) / 2
                val secondX = (side - 1 + sx * dy) / 2
                val secondY = (side - 1 + sy * dx) / 2
                require(readTrit(raw, side, stride, firstX, firstY) == expectedTrit) {
                    "Дзеркальні сектори PNG не збігаються"
                }
                require(readTrit(raw, side, stride, secondX, secondY) == expectedTrit) {
                    "Дзеркальні сектори PNG не збігаються"
                }
            }
        }
    }

    private fun readUInt32(data: ByteArray, offset: Int): Long {
        require(offset >= 0 && offset + 4 <= data.size) { "Обрізане 32-бітове поле PNG" }
        return ((data[offset].toLong() and 0xffL) shl 24) or
            ((data[offset + 1].toLong() and 0xffL) shl 16) or
            ((data[offset + 2].toLong() and 0xffL) shl 8) or
            (data[offset + 3].toLong() and 0xffL)
    }
}
