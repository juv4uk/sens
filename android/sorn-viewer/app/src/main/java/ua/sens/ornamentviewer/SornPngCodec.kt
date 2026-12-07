package ua.sens.ornamentviewer

import java.io.ByteArrayOutputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.zip.CRC32
import java.util.zip.DataFormatException
import java.util.zip.DeflaterOutputStream
import java.util.zip.Inflater

/** Canonical T5M PNG codec: direct program trits, no length prefix. */
internal object SornPngCodec {
    private val PNG_SIGNATURE = byteArrayOf(
        0x89.toByte(), 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A
    )
    private const val MAX_PNG_BYTES = 64 * 1024 * 1024
    private const val MAX_SIDE = 4096
    private const val RGB_STRIDE_BYTES = 3

    private data class Header(val side: Int, val compressed: ByteArray)

    fun isPng(file: ByteArray): Boolean {
        if (file.size < PNG_SIGNATURE.size) return false
        for (index in PNG_SIGNATURE.indices) if (file[index] != PNG_SIGNATURE[index]) return false
        return true
    }

    fun encode(source: ByteArray): ByteArray {
        val raster = SornRasterRenderer.render(T5mCodec.decodeBytes(source))
        val side = raster.side
        val raw = ByteArrayOutputStream(side * (side * RGB_STRIDE_BYTES + 1))
        for (y in 0 until side) {
            raw.write(0)
            for (x in 0 until side) {
                val pixel = raster.pixels[y * side + x]
                raw.write((pixel ushr 16) and 0xff)
                raw.write((pixel ushr 8) and 0xff)
                raw.write(pixel and 0xff)
            }
        }
        val compressed = ByteArrayOutputStream()
        DeflaterOutputStream(compressed).use { it.write(raw.toByteArray()) }
        val ihdr = ByteBuffer.allocate(13).order(ByteOrder.BIG_ENDIAN)
            .putInt(side).putInt(side).put(8).put(2).put(0).put(0).put(0).array()
        return ByteArrayOutputStream().also { output ->
            output.write(PNG_SIGNATURE)
            writeChunk(output, "IHDR", ihdr)
            writeChunk(output, "IDAT", compressed.toByteArray())
            writeChunk(output, "IEND", byteArrayOf())
        }.toByteArray()
    }

    fun decode(file: ByteArray): SornCodec.Document {
        require(file.size in (PNG_SIGNATURE.size + 12)..MAX_PNG_BYTES) {
            "Неприпустимий розмір PNG-файла"
        }
        require(isPng(file)) { "Це не PNG-файл" }
        val header = readStrictPng(file)
        val side = header.side
        val stride = side * RGB_STRIDE_BYTES
        val rawSize = side.toLong() * (stride.toLong() + 1L)
        require(rawSize <= MAX_PNG_BYTES.toLong()) { "Розпакований PNG перевищує ліміт" }
        val raw = inflateExactly(header.compressed, rawSize.toInt())
        for (row in 0 until side) {
            require(raw[row * (stride + 1)].toInt() == 0) { "Підтримується лише PNG filter 0" }
        }

        val n = side / 2
        val capacityLong = n.toLong() * (n.toLong() + 1L) / 2L
        require(capacityLong >= 4L) { "Растр замалий для T5M програми" }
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

        var tritCount = trits.size
        while (tritCount > 0 && trits[tritCount - 1] == 2) tritCount--
        val programTrits = trits.copyOf(tritCount)
        T5mCodec.validate(programTrits)
        require(SornCodec.calculateSide(tritCount) == side) {
            "Розмір PNG не є мінімальним для кількості тритів програми"
        }
        return SornCodec.Document(T5mCodec.encodeBytes(programTrits), programTrits, side)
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
            require(lengthLong <= (file.size - offset - 12).toLong()) { "Обрізаний PNG chunk" }
            val length = lengthLong.toInt()
            val kindOffset = offset + 4
            val bodyOffset = offset + 8
            val crcOffset = bodyOffset + length
            val nextOffset = crcOffset + 4
            val kind = String(file, kindOffset, 4, Charsets.US_ASCII)
            val crc = CRC32().apply { update(file, kindOffset, 4 + length) }
            require(crc.value == readUInt32(file, crcOffset)) { "Неправильний PNG CRC" }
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
                    require(width >= 4L && width == height && width % 2L == 0L &&
                        width <= MAX_SIDE.toLong()) {
                        "PNG має мати парні квадратні розміри 4..4096 px"
                    }
                    require(bitDepth == 8 && colorType == 2 && compressionMethod == 0 &&
                        filterMethod == 0 && interlaceMethod == 0) {
                        "Підтримується лише неінтерлейсований RGB8 PNG"
                    }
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
                    require(sawHeader && sawData && length == 0) { "Некоректний PNG IEND" }
                    sawEnd = true
                }
                else -> throw IllegalArgumentException("Заборонений PNG chunk: $kind")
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
            val output = ByteArray(expectedSize + 1)
            var total = 0
            while (!inflater.finished() && total < output.size) {
                val count = try {
                    inflater.inflate(output, total, output.size - total)
                } catch (failure: DataFormatException) {
                    throw IllegalArgumentException("Пошкоджений zlib-потік PNG", failure)
                }
                if (count > 0) total += count
                else if (inflater.needsDictionary()) throw IllegalArgumentException("PNG zlib потребує словник")
                else if (inflater.needsInput()) break
                else throw IllegalArgumentException("Не вдалося розпакувати PNG")
            }
            require(inflater.finished()) { "Неповний PNG zlib-потік" }
            require(total == expectedSize) { "Неправильна довжина PNG растра" }
            require(inflater.remaining == 0) { "Зайві дані після PNG zlib-потоку" }
            return output.copyOf(expectedSize)
        } finally {
            inflater.end()
        }
    }

    private fun readTrit(raw: ByteArray, side: Int, stride: Int, x: Int, y: Int): Int {
        require(x in 0 until side && y in 0 until side) { "Координата поза PNG" }
        val offset = y * (stride + 1) + 1 + x * RGB_STRIDE_BYTES
        val red = raw[offset].toInt() and 0xff
        val green = raw[offset + 1].toInt() and 0xff
        val blue = raw[offset + 2].toInt() and 0xff
        return when {
            red == 23 && green == 23 && blue == 23 -> 0
            red == 215 && green == 25 && blue == 32 -> 1
            red == 255 && green == 255 && blue == 255 -> 2
            else -> throw IllegalArgumentException("Піксель поза трійковою палітрою SENS")
        }
    }

    private fun verifyMirrorOrbit(
        raw: ByteArray, side: Int, stride: Int, x: Int, y: Int, expected: Int
    ) {
        val dx = 2 * x + 1 - side
        val dy = 2 * y + 1 - side
        for (sx in intArrayOf(-1, 1)) {
            for (sy in intArrayOf(-1, 1)) {
                val firstX = (side - 1 + sx * dx) / 2
                val firstY = (side - 1 + sy * dy) / 2
                val secondX = (side - 1 + sx * dy) / 2
                val secondY = (side - 1 + sy * dx) / 2
                require(readTrit(raw, side, stride, firstX, firstY) == expected) {
                    "Дзеркальні сектори PNG не збігаються"
                }
                require(readTrit(raw, side, stride, secondX, secondY) == expected) {
                    "Дзеркальні сектори PNG не збігаються"
                }
            }
        }
    }

    private fun writeChunk(output: ByteArrayOutputStream, type: String, body: ByteArray) {
        val typeBytes = type.toByteArray(Charsets.US_ASCII)
        writeUInt32(output, body.size)
        output.write(typeBytes)
        output.write(body)
        val crc = CRC32().apply { update(typeBytes); update(body) }.value
        writeUInt32(output, crc.toInt())
    }

    private fun writeUInt32(output: ByteArrayOutputStream, value: Int) {
        output.write((value ushr 24) and 0xff)
        output.write((value ushr 16) and 0xff)
        output.write((value ushr 8) and 0xff)
        output.write(value and 0xff)
    }

    private fun readUInt32(data: ByteArray, offset: Int): Long {
        require(offset >= 0 && offset + 4 <= data.size) { "Обрізане 32-бітове поле PNG" }
        return ((data[offset].toLong() and 0xffL) shl 24) or
            ((data[offset + 1].toLong() and 0xffL) shl 16) or
            ((data[offset + 2].toLong() and 0xffL) shl 8) or
            (data[offset + 3].toLong() and 0xffL)
    }
}
