package ua.sens.ornamentviewer

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioTrack
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlin.math.PI
import kotlin.math.sin
import kotlin.math.round

/**
 * AUDIO-TONE-1: each exact-width binary domain value has one unique frequency.
 * Trit 2 is silence. This is a human-audible projection, not a transport codec.
 */
internal object SensAudioEncoder {
    const val SAMPLE_RATE_HZ = 48_000
    const val TONE_DURATION_MS = 240
    const val WORD_PAUSE_MS = 300
    const val FIRST_EXTENDED_FREQUENCY_HZ = 3_898.0
    const val MAX_DOMAIN_WIDTH = 10
    const val TOTAL_FREQUENCIES = 2046

    private val JUST_INTONATION_RATIOS = doubleArrayOf(
        1.0,
        25.0 / 24.0,
        9.0 / 8.0,
        6.0 / 5.0,
        5.0 / 4.0,
        4.0 / 3.0,
        45.0 / 32.0,
        3.0 / 2.0,
        8.0 / 5.0,
        5.0 / 3.0,
        9.0 / 5.0,
        15.0 / 8.0
    )

    sealed interface Segment {
        val durationMs: Int

        data class Tone(
            val frequencyHz: Double,
            override val durationMs: Int,
            val domainWidth: Int,
            val value: Int
        ) : Segment

        data class Pause(
            override val durationMs: Int,
            val isWordSeparator: Boolean
        ) : Segment
    }

    /**
     * Domain value -> frequency.
     *
     * The first 63 values (D1-D5 plus D6 value 0) follow the supplied
     * 12-tone ratio table, rooted at A=108 Hz. From D6 value 1 onward,
     * a 10 Hz step allocates a unique tone to every remaining value through D10.
     * The final D10 tone is 23,718 Hz, below the 24 kHz Nyquist limit at 48 kHz.
     */
    fun frequencyForWord(bits: String): Double {
        require(bits.isNotEmpty() && bits.length <= MAX_DOMAIN_WIDTH) {
            "Аудіопроєкція підтримує D1–D10; ширина слова: ${bits.length}"
        }
        require(bits.all { it == '0' || it == '1' }) {
            "Доменне слово має містити лише 0 та 1"
        }

        val width = bits.length
        val value = bits.fold(0) { acc, bit -> (acc shl 1) or (bit - '0') }
        val globalIndex = (1 shl width) - 2 + value
        return frequencyForGlobalIndex(globalIndex)
    }

    fun frequencyForGlobalIndex(index: Int): Double {
        require(index in 0 until TOTAL_FREQUENCIES) {
            "Частотний індекс поза драбинкою D1–D10: $index"
        }

        if (index <= 62) {
            val octave = index / JUST_INTONATION_RATIOS.size
            val degree = index % JUST_INTONATION_RATIOS.size
            val value = 108.0 * (1 shl octave) * JUST_INTONATION_RATIOS[degree]
            return round(value * 1_000.0) / 1_000.0
        }

        return FIRST_EXTENDED_FREQUENCY_HZ + (index - 63) * 10.0
    }

    /**
     * One complete binary word produces one domain-value-specific tone.
     * Trit 2 produces silence and is never assigned a frequency.
     */
    fun segments(trits: IntArray): Sequence<Segment> = sequence {
        require(trits.isNotEmpty()) { "Порожній T5M-потік" }
        require(trits.all { it in 0..2 }) { "T5M містить трит поза діапазоном 0..2" }

        var bits = StringBuilder()
        for (trit in trits) {
            when (trit) {
                0, 1 -> bits.append(if (trit == 0) '0' else '1')
                2 -> {
                    require(bits.isNotEmpty()) { "Порожнє слово перед роздільником 2" }
                    val word = bits.toString()
                    yield(
                        Segment.Tone(
                            frequencyHz = frequencyForWord(word),
                            durationMs = TONE_DURATION_MS,
                            domainWidth = word.length,
                            value = word.toInt(2)
                        )
                    )
                    bits = StringBuilder()
                    yield(Segment.Pause(WORD_PAUSE_MS, isWordSeparator = true))
                }
            }
        }

        require(bits.isNotEmpty()) { "T5M закінчується роздільником 2" }
        val word = bits.toString()
        yield(
            Segment.Tone(
                frequencyHz = frequencyForWord(word),
                durationMs = TONE_DURATION_MS,
                domainWidth = word.length,
                value = word.toInt(2)
            )
        )
    }

    fun domainFrequencyRange(width: Int): Pair<Double, Double> {
        require(width in 1..MAX_DOMAIN_WIDTH)
        return frequencyForGlobalIndex((1 shl width) - 2) to
            frequencyForGlobalIndex((1 shl (width + 1)) - 3)
    }
}

internal object SensAudioPlayer {
    private const val CHUNK_SAMPLES = 2_048
    private const val AMPLITUDE = 0.72
    private const val FADE_MS = 5

    suspend fun play(context: Context, trits: IntArray) = withContext(Dispatchers.IO) {
        val sampleRate = SensAudioEncoder.SAMPLE_RATE_HZ
        val minBuffer = AudioTrack.getMinBufferSize(
            sampleRate,
            AudioFormat.CHANNEL_OUT_MONO,
            AudioFormat.ENCODING_PCM_16BIT
        )
        check(minBuffer > 0) { "Android не підтримує потрібний аудіоформат" }

        val track = AudioTrack.Builder()
            .setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_MEDIA)
                    .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                    .build()
            )
            .setAudioFormat(
                AudioFormat.Builder()
                    .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                    .setSampleRate(sampleRate)
                    .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
                    .build()
            )
            .setTransferMode(AudioTrack.MODE_STREAM)
            .setBufferSizeInBytes(maxOf(minBuffer, CHUNK_SAMPLES * 2))
            .build()

        check(track.state == AudioTrack.STATE_INITIALIZED) {
            "Не вдалося ініціалізувати Android AudioTrack"
        }

        var framesWritten = 0L
        try {
            track.setVolume(0.82f)
            track.play()

            for (segment in SensAudioEncoder.segments(trits)) {
                val segmentSamples = sampleRate * segment.durationMs / 1_000
                var segmentOffset = 0
                while (segmentOffset < segmentSamples) {
                    currentCoroutineContext().ensureActive()
                    val count = minOf(CHUNK_SAMPLES, segmentSamples - segmentOffset)
                    val buffer = ShortArray(count)

                    if (segment is SensAudioEncoder.Segment.Tone) {
                        val fadeSamples = maxOf(1, sampleRate * FADE_MS / 1_000)
                        for (index in 0 until count) {
                            val absolute = segmentOffset + index
                            val attack = (absolute.toDouble() / fadeSamples).coerceIn(0.0, 1.0)
                            val release = ((segmentSamples - absolute - 1).toDouble() / fadeSamples)
                                .coerceIn(0.0, 1.0)
                            val envelope = minOf(attack, release)
                            val phase = 2.0 * PI * segment.frequencyHz * absolute / sampleRate
                            val value = sin(phase) * AMPLITUDE * envelope
                            buffer[index] = (value * Short.MAX_VALUE).toInt().toShort()
                        }
                    }

                    var written = 0
                    while (written < count) {
                        currentCoroutineContext().ensureActive()
                        val result = track.write(
                            buffer,
                            written,
                            count - written,
                            AudioTrack.WRITE_BLOCKING
                        )
                        check(result > 0) { "Помилка запису аудіобуфера: $result" }
                        written += result
                    }

                    segmentOffset += count
                    framesWritten += count
                }
            }

            while (track.playbackHeadPosition.toLong() < framesWritten) {
                currentCoroutineContext().ensureActive()
                delay(10)
            }
        } finally {
            if (track.playState == AudioTrack.PLAYSTATE_PLAYING) {
                runCatching { track.stop() }
            }
            track.release()
        }
    }
}

@Composable
internal fun SensAudioPanel(
    document: SornCodec.Document,
    modifier: Modifier = Modifier
) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var playbackJob by remember(document) { mutableStateOf<Job?>(null) }
    var status by remember(document) { mutableStateOf("Готово до відтворення") }
    val playing = playbackJob?.isActive == true
    val wordCount = remember(document) { SensProjectionData.from(document.trits).wordCount }

    DisposableEffect(document) {
        onDispose { playbackJob?.cancel() }
    }

    Column(
        modifier = modifier.verticalScroll(rememberScrollState()),
        verticalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        Text("Аудіопроєкція SENS", style = MaterialTheme.typography.titleLarge)
        Text(
            "Кожне значення D1–D10 має власну частоту. D1: 108–112,5 Гц; D2: 121,5–144 Гц. D3–D5 продовжують співвідношення з таблиці; D6–D10 отримують унікальні кроки по 10 Гц.",
            style = MaterialTheme.typography.bodySmall
        )
        Card(colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface)) {
            Column(
                modifier = Modifier.fillMaxWidth().padding(14.dp),
                verticalArrangement = Arrangement.spacedBy(6.dp)
            ) {
                Text("Кількість частот", style = MaterialTheme.typography.titleMedium)
                for (width in 1..SensAudioEncoder.MAX_DOMAIN_WIDTH) {
                    val range = SensAudioEncoder.domainFrequencyRange(width)
                    Text(
                        "D$width · ${1 shl width} частот · ${formatHz(range.first)}–${formatHz(range.second)} Гц",
                        style = MaterialTheme.typography.bodySmall
                    )
                }
                Text(
                    "Разом: ${SensAudioEncoder.TOTAL_FREQUENCIES} різних частот",
                    style = MaterialTheme.typography.titleSmall
                )
            }
        }
        Text(
            "1 слово = 1 тон; 2 = тиша ${SensAudioEncoder.WORD_PAUSE_MS} мс. Частота тону однозначно визначає ширину й значення слова.",
            style = MaterialTheme.typography.bodySmall
        )
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Button(
                onClick = {
                    val source = document.trits.copyOf()
                    playbackJob = scope.launch {
                        status = "Відтворення…"
                        try {
                            SensAudioPlayer.play(context, source)
                            status = "Відтворення завершено"
                        } catch (cancelled: CancellationException) {
                            throw cancelled
                        } catch (failure: Exception) {
                            status = failure.message ?: "Помилка відтворення"
                        } finally {
                            playbackJob = null
                        }
                    }
                },
                enabled = !playing
            ) {
                Text(if (playing) "Відтворюється…" else "Відтворити")
            }
            OutlinedButton(
                onClick = {
                    playbackJob?.cancel()
                    status = "Відтворення зупинено"
                },
                enabled = playing
            ) {
                Text("Зупинити")
            }
        }
        Text(status, style = MaterialTheme.typography.bodySmall)
        Text(
            "Потік: ${document.tritCount} тритів · $wordCount слів",
            style = MaterialTheme.typography.labelMedium
        )
        Text(
            "Обмеження: Android генерує окремі частоти до 23 718 Гц при 48 кГц PCM. Вбудований динамік і слух людини не гарантують чутності або розрізнення всіх високих частот; перевірка декодером потребує спектрального аналізу.",
            style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant
        )
    }
}

private fun formatHz(value: Double): String =
    if (value % 1.0 == 0.0) value.toInt().toString()
    else value.toString().trimEnd('0').trimEnd('.')
