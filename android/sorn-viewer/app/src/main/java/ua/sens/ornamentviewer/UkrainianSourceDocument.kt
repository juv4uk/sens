package ua.sens.ornamentviewer

import java.nio.ByteBuffer
import java.nio.charset.CodingErrorAction
import java.nio.charset.StandardCharsets

/** Exact UTF-8 source view; it deliberately does not claim a T5M semantic round-trip. */
internal data class UkrainianSourceDocument(
    val fileName: String,
    val text: String
) {
    companion object {
        const val MAX_BYTES = 1024 * 1024

        fun from(fileName: String, bytes: ByteArray): UkrainianSourceDocument {
            require(fileName.endsWith(".lisp", ignoreCase = true)) {
                "Для української проєкції виберіть файл .lisp"
            }
            require(bytes.isNotEmpty() && bytes.size <= MAX_BYTES) {
                "Порожнє джерело або перевищено ліміт 1 МіБ"
            }
            val decoder = StandardCharsets.UTF_8.newDecoder()
                .onMalformedInput(CodingErrorAction.REPORT)
                .onUnmappableCharacter(CodingErrorAction.REPORT)
            val text = decoder.decode(ByteBuffer.wrap(bytes)).toString()
            require(text.trimStart().startsWith("(")) {
                "Джерело не починається з відкривальної дужки SENS/Lisp"
            }
            require(!text.contains('\u0000')) { "Джерело містить нульовий символ" }
            return UkrainianSourceDocument(fileName, text)
        }
    }
}
