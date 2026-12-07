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

/**
 * Human-audible SENS projection. It preserves the exact binary word stream:
 * word width selects the carrier; 0/1 select short/long pulses; trit 2 is silence.
 * This is a presentation profile, not a semantic decoder or transport codec.
 */
internal object SensAudioEncoder {
    const val SAMPLE_RATE_HZ = 48_000
    const val ZERO_PULSE_MS = 90
    const val ONE_PULSE_MS = 180
    const val BIT_GAP_MS = 35
    const val WORD_PAUSE_MS = 260

    sealed interface Segment {
        data class Tone(
            val frequencyHz: Int,
            val durationMs: Int,
            val bit: Int
        ) : Segment

        data class Pause(
            val durationMs: Int,
            val isWordSeparator: Boolean
        ) : Segment
    }

    /**
     * D1=100 Hz, D2=110 Hz, ... D12=210 Hz.
     * The numeric ladder continues D24=220, D48=230, D96=240, ...
     */
    fun frequencyForNumericWidth(width: Int): Int {
        require(width >= 24 && width % 12 == 0) {
            "Очікується числова ширина D24, D48, D96…"
        }
        val ratio = width / 12
        require(ratio >= 2 && ratio and (ratio - 1) == 0) {
            "Числова ширина має подвоюватися від D12"
        }
        val doublingRank = Integer.numberOfTrailingZeros(ratio)
        return 210 + doublingRank * 10
    }

    fun frequencyForDomain(width: Int): Int = when {
        width in 1..12 -> 90 + width * 10
        width >= 24 -> frequencyForNumericWidth(width)
        else -> throw IllegalArgumentException("Немає аудіочастоти для ширини $width")
    }

    /**
     * Emits one pulse per binary digit. 0 is short, 1 is long.
     * A trit 2 is always a long silent word separator.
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
                    val frequency = frequencyForDomain(bits.length)
                    for (index in bits.indices) {
                        val bit = if (bits[index] == '0') 0 else 1
                        yield(
                            Segment.Tone(
                                frequencyHz = frequency,
                                durationMs = if (bit == 0) ZERO_PULSE_MS else ONE_PULSE_MS,
                                bit = bit
                            )
                        )
                        if (index < bits.lastIndex) {
                            yield(Segment.Pause(BIT_GAP_MS, isWordSeparator = false))
                        }
                    }
                    bits = StringBuilder()
                    yield(Segment.Pause(WORD_PAUSE_MS, isWordSeparator = true))
                }
            }
        }

        require(bits.isNotEmpty()) { "T5M закінчується роздільником 2" }
        val frequency = frequencyForDomain(bits.length)
        for (index in bits.indices) {
            val bit = if (bits[index] == '0') 0 else 1
            yield(
                Segment.Tone(
                    frequencyHz = frequency,
                    durationMs = if (bit == 0) ZERO_PULSE_MS else ONE_PULSE_MS,
                    bit = bit
                )
            )
            if (index < bits.lastIndex) {
                yield(Segment.Pause(BIT_GAP_MS, isWordSeparator = false))
            }
        }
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
            "Частота задає доменний рівень: D1 — 100 Гц, далі +10 Гц на рівень; D12 — 210 Гц, D24 — 220 Гц, D48 — 230 Гц, D96 — 240 Гц.",
            style = MaterialTheme.typography.bodySmall
        )
        Card(colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface)) {
            Column(
                modifier = Modifier.fillMaxWidth().padding(14.dp),
                verticalArrangement = Arrangement.spacedBy(6.dp)
            ) {
                Text("Кодування тритів", style = MaterialTheme.typography.titleMedium)
                Text("0 — короткий тон · 1 — довгий тон · 2 — пауза")
                Text(
                    "${SensAudioEncoder.ZERO_PULSE_MS} мс / ${SensAudioEncoder.ONE_PULSE_MS} мс · між бітами ${SensAudioEncoder.BIT_GAP_MS} мс · пауза 2: ${SensAudioEncoder.WORD_PAUSE_MS} мс",
                    style = MaterialTheme.typography.bodySmall
                )
            }
        }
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
            "Нотатка: 100 Гц може звучати тихо на вбудованому динаміку смартфона; навушники або зовнішній динамік відтворять низькі тони краще. Це звукова проєкція бітів, а не зміна чи виконання програми.",
            style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant
        )
    }
}
