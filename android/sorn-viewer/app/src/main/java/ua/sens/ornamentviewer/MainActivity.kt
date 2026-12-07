package ua.sens.ornamentviewer

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.provider.OpenableColumns
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.compose.setContent
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectTransformGestures
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.FilterQuality
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContent { SornViewerApp() }
    }
}

@Composable
private fun SornViewerApp() {
    val context = androidx.compose.ui.platform.LocalContext.current
    val scope = rememberCoroutineScope()
    var document by remember { mutableStateOf<SornCodec.Document?>(null) }
    var bitmap by remember { mutableStateOf<Bitmap?>(null) }
    var image by remember { mutableStateOf<ImageBitmap?>(null) }
    var fileName by remember { mutableStateOf<String?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var notice by remember { mutableStateOf("Відкрийте .sens, .sorn або канонічний PNG") }
    var sourceFromPng by remember { mutableStateOf(false) }
    var pendingSource by remember { mutableStateOf<ByteArray?>(null) }
    var loading by remember { mutableStateOf(false) }
    var zoom by remember { mutableFloatStateOf(1f) }
    var pan by remember { mutableStateOf(Offset.Zero) }
    var projection by remember { mutableStateOf(SensProjection.ORNAMENT) }
    var ukrainianSource by remember { mutableStateOf<UkrainianSourceDocument?>(null) }

    val openDocument = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri: Uri? ->
        if (uri != null) {
            scope.launch {
                loading = true
                error = null
                try {
                    val bytes = withContext(Dispatchers.IO) {
                        context.contentResolver.openInputStream(uri)?.use { input ->
                            val output = java.io.ByteArrayOutputStream()
                            val buffer = ByteArray(8192)
                            var total = 0
                            while (true) {
                                val read = input.read(buffer)
                                if (read < 0) break
                                total += read
                                require(total <= 64 * 1024 * 1024) { "Файл більший за ліміт 64 МіБ" }
                                output.write(buffer, 0, read)
                            }
                            output.toByteArray()
                        } ?: error("Не вдалося відкрити файл")
                    }
                    val displayName = context.queryDisplayName(uri)
                    val inputKind = when {
                        SornCodec.isPng(bytes) -> "png"
                        SornCodec.isSorn(bytes) -> "sorn"
                        displayName?.endsWith(".sens", ignoreCase = true) == true -> "sens"
                        else -> error("Відкривайте .sens, .sorn або канонічний PNG")
                    }
                    val decoded = withContext(Dispatchers.Default) {
                        when (inputKind) {
                            "png" -> SornCodec.decodePng(bytes)
                            "sorn" -> SornCodec.decode(bytes)
                            else -> SornCodec.decodeT5m(bytes)
                        }
                    }
                    val rendered = withContext(Dispatchers.Default) {
                        if (inputKind == "png") {
                            BitmapFactory.decodeByteArray(bytes, 0, bytes.size)?.also { image ->
                                require(image.width == decoded.side && image.height == decoded.side) {
                                    "Розміри декодованого PNG не збігаються з геометрією SORN"
                                }
                            } ?: error("Android не зміг відкрити перевірений PNG")
                        } else {
                            SornCodec.render(decoded)
                        }
                    }
                    document = decoded
                    projection = SensProjection.ORNAMENT
                    bitmap = rendered
                    image = rendered.asImageBitmap()
                    fileName = displayName ?: when (inputKind) {
                        "png" -> "ornament.png"
                        "sens" -> "program.sens"
                        else -> "ornament.sorn"
                    }
                    sourceFromPng = inputKind == "png"
                    zoom = 1f
                    pan = Offset.Zero
                    notice = when (inputKind) {
                        "png" -> "PNG перевірено; T5M .sens відновлено без втрат"
                        "sens" -> "T5M .sens перевірено та відображено"
                        else -> "SORN перевірено та відкрито"
                    }
                } catch (failure: Exception) {
                    document = null
                    bitmap = null
                    image = null
                    fileName = null
                    sourceFromPng = false
                    error = failure.message ?: "Не вдалося прочитати .sens, .sorn або PNG"
                } finally {
                    loading = false
                }
            }
        }
    }

    val openUkrainianSource = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri: Uri? ->
        if (uri != null) {
            scope.launch {
                loading = true
                error = null
                try {
                    val bytes = withContext(Dispatchers.IO) {
                        context.contentResolver.openInputStream(uri)?.use { input ->
                            val output = java.io.ByteArrayOutputStream()
                            val buffer = ByteArray(8192)
                            var total = 0
                            while (true) {
                                val read = input.read(buffer)
                                if (read < 0) break
                                total += read
                                require(total <= UkrainianSourceDocument.MAX_BYTES) { "Українське джерело перевищує 1 МіБ" }
                                output.write(buffer, 0, read)
                            }
                            output.toByteArray()
                        } ?: error("Не вдалося відкрити .lisp")
                    }
                    val name = context.queryDisplayName(uri) ?: "program.lisp"
                    ukrainianSource = UkrainianSourceDocument.from(name, bytes)
                    projection = SensProjection.UKR_SOURCE
                    notice = "Українське джерело відкрито дослівно; зв'язок із T5M окремо не перевірявся"
                } catch (failure: Exception) {
                    error = failure.message ?: "Не вдалося прочитати українське джерело"
                } finally {
                    loading = false
                }
            }
        }
    }

    val exportDocument = rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("image/png")) { uri: Uri? ->
        val source = bitmap
        if (uri != null && source != null) {
            scope.launch {
                try {
                    withContext(Dispatchers.IO) {
                        context.contentResolver.openOutputStream(uri)?.use { output ->
                            check(source.compress(Bitmap.CompressFormat.PNG, 100, output)) {
                                "Не вдалося створити PNG"
                            }
                        } ?: error("Не вдалося створити файл")
                    }
                    notice = "PNG експортовано"
                    error = null
                } catch (failure: Exception) {
                    error = failure.message ?: "Помилка експорту"
                }
            }
        }
    }

    val saveRecoveredSource = rememberLauncherForActivityResult(
        ActivityResultContracts.CreateDocument("application/octet-stream")
    ) { uri: Uri? ->
        val source = pendingSource
        pendingSource = null
        if (uri != null && source != null) {
            scope.launch {
                try {
                    withContext(Dispatchers.IO) {
                        context.contentResolver.openOutputStream(uri)?.use { output ->
                            output.write(source)
                        } ?: error("Не вдалося створити файл")
                    }
                    notice = "Початкові байти збережено без змін"
                    error = null
                } catch (failure: Exception) {
                    error = failure.message ?: "Не вдалося зберегти відновлені байти"
                }
            }
        }
    }

    MaterialTheme {
        Surface(modifier = Modifier.fillMaxSize(), color = Color(0xFFF5F3EF)) {
            Column(
                modifier = Modifier.fillMaxSize().padding(horizontal = 18.dp, vertical = 16.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp)
            ) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Column(modifier = Modifier.weight(1f)) {
                        Text("SENS ORNAMENT", style = MaterialTheme.typography.labelLarge, color = Color(0xFFB3262D), letterSpacing = 2.sp)
                        Text("Переглядач SORN", style = MaterialTheme.typography.headlineSmall)
                    }
                    Text("v0.1", color = Color(0xFF77736E), style = MaterialTheme.typography.labelMedium)
                }

                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Button(
                        onClick = { openDocument.launch(arrayOf("*/*")) },
                        enabled = !loading,
                        modifier = Modifier.weight(1f)
                    ) { Text(if (loading) "Читаю…" else "Відкрити .sens / .sorn / PNG") }
                    OutlinedButton(
                        onClick = { openUkrainianSource.launch(arrayOf("text/*", "application/octet-stream", "*/*")) },
                        enabled = !loading,
                        modifier = Modifier.weight(1f)
                    ) { Text("Відкрити .lisp") }
                    OutlinedButton(
                        onClick = {
                            val name = (fileName ?: "ornament.sorn").substringBeforeLast('.') + ".png"
                            exportDocument.launch(name)
                        },
                        enabled = bitmap != null && !loading
                    ) { Text("PNG") }
                }

                if (sourceFromPng && document != null) {
                    OutlinedButton(
                        modifier = Modifier.fillMaxWidth(),
                        onClick = {
                            document?.source?.let { source ->
                                pendingSource = source.copyOf()
                                val baseName = (fileName ?: "ornament.png").substringBeforeLast('.', "ornament")
                                saveRecoveredSource.launch("$baseName.restored.sens")
                            }
                        },
                        enabled = !loading
                    ) { Text("Зберегти відновлений .sens") }
                }

                if (document != null || ukrainianSource != null) {
                    Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        SensProjection.entries.filter { it != SensProjection.UKR_SOURCE || ukrainianSource != null }.forEach { item ->
                            if (projection == item) Button(onClick = { projection = item }) { Text(item.title) }
                            else OutlinedButton(onClick = { projection = item }) { Text(item.title) }
                        }
                    }
                }
                Card(
                    modifier = Modifier.weight(1f).fillMaxWidth(),
                    shape = RoundedCornerShape(22.dp),
                    colors = CardDefaults.cardColors(containerColor = Color(0xFFE7E3DC))
                ) {
                    Box(modifier = Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                        if (projection == SensProjection.UKR_SOURCE && ukrainianSource != null) {
                            UkrainianSourcePanel(ukrainianSource!!, Modifier.fillMaxSize().padding(16.dp))
                        } else if (image != null && document != null) {
                            when (projection) {
                                SensProjection.ORNAMENT -> {
                                    OrnamentCanvas(image!!, zoom, pan, { z, p -> zoom=z; pan=p }, Modifier.fillMaxSize().padding(8.dp))
                                    Column(Modifier.align(Alignment.BottomEnd).padding(12.dp), horizontalAlignment=Alignment.End) {
                                        OutlinedButton(onClick={zoom=1f;pan=Offset.Zero}) { Text("Скинути масштаб") }
                                    }
                                }
                                SensProjection.AUDIO -> SensAudioPanel(document!!, Modifier.fillMaxSize().padding(16.dp))
                                SensProjection.UKR_SOURCE -> Unit
                                SensProjection.UK, SensProjection.UKR, SensProjection.SAN, SensProjection.EN, SensProjection.SYM -> HumanProjectionPanel(document!!, projection, Modifier.fillMaxSize().padding(16.dp))
                                else -> SensProjectionPanel(document!!,projection,Modifier.fillMaxSize().padding(16.dp))
                            }
                        } else {
                            Column(horizontalAlignment = Alignment.CenterHorizontally, modifier = Modifier.padding(28.dp)) {
                                Text("◇", fontSize = 56.sp, color = Color(0xFFB3262D))
                                Spacer(Modifier.height(10.dp))
                                Text("Тут з’явиться ваша програма", style = MaterialTheme.typography.titleMedium)
                                Text("Відкрийте .sens / .sorn / PNG або окремо українське джерело .lisp", color = Color(0xFF6F6A63), style = MaterialTheme.typography.bodyMedium)
                            }
                        }
                    }
                }

                Card(shape = RoundedCornerShape(18.dp), colors = CardDefaults.cardColors(containerColor = Color.White)) {
                    Column(modifier = Modifier.fillMaxWidth().padding(14.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        Text(fileName ?: "Файл не відкрито", style = MaterialTheme.typography.titleSmall)
                        val current = document
                        if (current != null) {
                            Text("${current.sourceBytes} байт джерела · ${current.tritCount} тритів · ${current.side} × ${current.side} px", style = MaterialTheme.typography.bodySmall)
                        } else {
                            Text(notice, style = MaterialTheme.typography.bodySmall, color = Color(0xFF6F6A63))
                        }
                        Row(horizontalArrangement = Arrangement.spacedBy(14.dp), verticalAlignment = Alignment.CenterVertically) {
                            PaletteItem(Color(0xFF171717), "0 чорний")
                            PaletteItem(Color(0xFFD71920), "1 червоний")
                            PaletteItem(Color.White, "2 білий", outlined = true)
                        }
                        if (error != null) Text(error!!, color = Color(0xFFB3262D), style = MaterialTheme.typography.bodySmall)
                        else if (current != null) Text(notice, color = Color(0xFF34734A), style = MaterialTheme.typography.bodySmall)
                    }
                }
                Text(
                    when (projection) {
                        SensProjection.ORNAMENT -> "Орнамент: щипок — масштаб · перетягування — переміщення"
                        SensProjection.AUDIO -> "Аудіо: 2046 унікальних тонів D1–D10 · D1 від 108 Гц · 2 — пауза"
                        SensProjection.UKR_SOURCE -> "Окремий .lisp · відповідність орнаменту не заявляється"
                        SensProjection.UK, SensProjection.UKR, SensProjection.SAN, SensProjection.EN, SensProjection.SYM -> "Людська проєкція з точних ширин і канонічних таблиць; невідомі слова позначені явно"
                        else -> "Технічні проєкції показують той самий T5M-потік"
                    },
                    color=Color(0xFF77736E), style=MaterialTheme.typography.labelSmall
                )
            }
        }
    }
}


@Composable
private fun UkrainianSourcePanel(source: UkrainianSourceDocument, modifier: Modifier = Modifier) {
    Column(modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Text("Повна українська поверхня · укр", style = MaterialTheme.typography.titleLarge)
        Text(
            "Це точний текст відкритого .lisp. Назви визначаються чинними доменними таблицями SENS; переглядач не перекладає машинні біти навмання.",
            style = MaterialTheme.typography.bodySmall,
            color = Color(0xFF6F6A63)
        )
        Text(source.fileName, style = MaterialTheme.typography.labelMedium, color = Color(0xFF77736E))
        Card(colors = CardDefaults.cardColors(containerColor = Color.White)) {
            Text(
                source.text,
                modifier = Modifier.fillMaxWidth().padding(14.dp),
                style = MaterialTheme.typography.bodyMedium
            )
        }
        Text(
            "Важливо: відкритий .lisp показано як джерело. Його відповідність раніше відкритому .sens не доведена цим переглядом.",
            style = MaterialTheme.typography.bodySmall,
            color = Color(0xFF8A4B20)
        )
    }
}


@Composable
private fun HumanProjectionPanel(document: SornCodec.Document, projection: SensProjection, modifier: Modifier = Modifier) {
    val data = remember(document) { SensProjectionData.from(document.trits) }
    val surface = when (projection) {
        SensProjection.UK -> HumanSurface.UK
        SensProjection.UKR -> HumanSurface.UKR
        SensProjection.SAN -> HumanSurface.SAN
        SensProjection.EN -> HumanSurface.EN
        else -> HumanSurface.SYM
    }
    val result = remember(data, surface) { HumanProjection.render(data.words, surface) }
    Column(modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Text("Проєкція ${surface.title}", style = MaterialTheme.typography.titleLarge)
        Text("Побудовано безпосередньо з декодованих слів орнаменту за канонічними таблицями SENS. D2 відтворює структуру; D7 використовує ратифіковану клавіатурну проєкцію v2.", style = MaterialTheme.typography.bodySmall, color = Color(0xFF6F6A63))
        Card(colors = CardDefaults.cardColors(containerColor = Color.White)) {
            Text(result.text, modifier = Modifier.fillMaxWidth().padding(14.dp), style = MaterialTheme.typography.bodyMedium)
        }
        Text("Розпізнано: ${result.mappedWords} · невідомі/непідтримані: ${result.unresolvedWords}", style = MaterialTheme.typography.labelMedium)
        if (result.unresolvedWords > 0) Text("Нерозпізнані слова залишено як ⟦Wширина:біти⟧. Це часткова людська проєкція, а не повна семантична реконструкція.", style = MaterialTheme.typography.bodySmall, color = Color(0xFF8A4B20))
    }
}

@Composable
private fun SensProjectionPanel(document:SornCodec.Document,projection:SensProjection,modifier:Modifier=Modifier) {
 val data=remember(document) { SensProjectionData.from(document.trits) }
 Column(modifier.verticalScroll(rememberScrollState()),verticalArrangement=Arrangement.spacedBy(10.dp)) {
  when(projection) {
   SensProjection.ORNAMENT, SensProjection.AUDIO -> Unit
   SensProjection.UKR_SOURCE, SensProjection.UK, SensProjection.UKR, SensProjection.SAN, SensProjection.EN, SensProjection.SYM -> Unit
   SensProjection.WORDS -> {
    Text("Слова T5M",style=MaterialTheme.typography.titleLarge)
    Text("Роздільник 2 відділяє слова. Це проєкція потоку, не синтаксичне AST.",style=MaterialTheme.typography.bodySmall,color=Color(0xFF6F6A63))
    data.words.take(500).forEach { word ->
     Card(colors=CardDefaults.cardColors(containerColor=Color.White)) {
      Row(Modifier.fillMaxWidth().padding(10.dp),verticalAlignment=Alignment.CenterVertically) {
       Text(word.index.toString().padStart(3,'0'),color=Color(0xFF8A837B))
       Text(word.bits,Modifier.weight(1f).padding(horizontal=12.dp),style=MaterialTheme.typography.titleMedium)
       Text("трит ${word.startTrit}…",color=Color(0xFF77736E),style=MaterialTheme.typography.labelSmall)
      }
     }
    }
    if(data.wordCount>500) Text("Показано перші 500 із ${data.wordCount} слів.")
   }
   SensProjection.TRITS -> {
    Text("Послідовність тритів",style=MaterialTheme.typography.titleLarge)
    Text("0 — чорний · 1 — червоний · 2 — білий роздільник",style=MaterialTheme.typography.bodySmall)
    document.trits.take(1200).toList().chunked(40).forEachIndexed { rowIndex,row ->
     Row(horizontalArrangement=Arrangement.spacedBy(3.dp)) {
      row.forEach { trit ->
       val color=when(trit){0->Color(0xFF171717);1->Color(0xFFD71920);else->Color.White}
       Box(Modifier.weight(1f).height(24.dp).background(color,RoundedCornerShape(3.dp)))
      }
     }
     Text((rowIndex*40).toString().padStart(4,'0'),style=MaterialTheme.typography.labelSmall,color=Color(0xFF77736E))
    }
    if(document.tritCount>1200) Text("Показано перші 1200 із ${document.tritCount} тритів.")
   }
   SensProjection.BYTES -> {
    Text("Фізичне пакування T5M",style=MaterialTheme.typography.titleLarge)
    Text("П'ять тритів утворюють один байт за основою 3 (0…242).",style=MaterialTheme.typography.bodySmall)
    data.packedGroups.take(500).forEachIndexed { index,value ->
     Row(Modifier.fillMaxWidth().background(Color.White,RoundedCornerShape(8.dp)).padding(10.dp),horizontalArrangement=Arrangement.SpaceBetween) {
      Text(index.toString().padStart(4,'0'),color=Color(0xFF77736E))
      Text(value.toString().padStart(3,'0'),style=MaterialTheme.typography.titleMedium)
      Text("0x%02X".format(value),color=Color(0xFF77736E))
     }
    }
    if(data.packedGroups.size>500) Text("Показано перші 500 із ${data.packedGroups.size} груп.")
   }
   SensProjection.OVERVIEW -> {
    Text("Огляд програми",style=MaterialTheme.typography.titleLarge)
    ProjectionMetric("Слів",data.wordCount.toString())
    ProjectionMetric("Тритів",data.tritCount.toString())
    ProjectionMetric("Бітів 0",data.zeroCount.toString())
    ProjectionMetric("Бітів 1",data.oneCount.toString())
    ProjectionMetric("Роздільників 2",data.separatorCount.toString())
    ProjectionMetric("Фізичних байтів",document.sourceBytes.toString())
    Text("Початок: ${data.words.firstOrNull()?.bits ?: "—"}",style=MaterialTheme.typography.titleMedium)
    Text("Це огляд реального потоку; синтаксичне дерево потребує авторитетного парсера SENS.",style=MaterialTheme.typography.bodySmall,color=Color(0xFF6F6A63))
   }
  }
 }
}
@Composable
private fun ProjectionMetric(label:String,value:String) {
 Row(Modifier.fillMaxWidth().background(Color.White,RoundedCornerShape(8.dp)).padding(12.dp),horizontalArrangement=Arrangement.SpaceBetween) {
  Text(label,color=Color(0xFF6F6A63));Text(value,style=MaterialTheme.typography.titleMedium)
 }
}

@Composable
private fun PaletteItem(color: Color, label: String, outlined: Boolean = false) {
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(5.dp)) {
        Box(
            modifier = Modifier.size(13.dp).background(color, CircleShape)
        ) {
            if (outlined) Box(Modifier.fillMaxSize().background(Color.Transparent))
        }
        Text(label, style = MaterialTheme.typography.labelSmall)
    }
}

@Composable
private fun OrnamentCanvas(
    image: ImageBitmap,
    zoom: Float,
    pan: Offset,
    onTransform: (Float, Offset) -> Unit,
    modifier: Modifier = Modifier
) {
    Canvas(
        modifier = modifier.pointerInput(image, zoom, pan) {
            detectTransformGestures { _, panChange, zoomChange, _ ->
                onTransform(
                    (zoom * zoomChange).coerceIn(1f, 24f),
                    pan + panChange
                )
            }
        }
    ) {
        val fit = minOf(size.width / image.width, size.height / image.height)
        val width = (image.width * fit * zoom).toInt().coerceAtLeast(1)
        val height = (image.height * fit * zoom).toInt().coerceAtLeast(1)
        val left = ((size.width - width) / 2f + pan.x).toInt()
        val top = ((size.height - height) / 2f + pan.y).toInt()
        drawImage(
            image = image,
            dstOffset = IntOffset(left, top),
            dstSize = IntSize(width, height),
            filterQuality = FilterQuality.None
        )
    }
}

private fun android.content.Context.queryDisplayName(uri: Uri): String? {
    return contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { cursor ->
        if (cursor.moveToFirst()) cursor.getString(0) else null
    }
}
