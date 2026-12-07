package ua.sens.ornamentviewer

import android.graphics.Bitmap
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
    var notice by remember { mutableStateOf("Відкрийте файл .sorn, щоб побачити орнамент") }
    var loading by remember { mutableStateOf(false) }
    var zoom by remember { mutableFloatStateOf(1f) }
    var pan by remember { mutableStateOf(Offset.Zero) }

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
                    val decoded = withContext(Dispatchers.Default) { SornCodec.decode(bytes) }
                    val rendered = withContext(Dispatchers.Default) { SornCodec.render(decoded) }
                    document = decoded
                    bitmap = rendered
                    image = rendered.asImageBitmap()
                    fileName = context.queryDisplayName(uri) ?: "ornament.sorn"
                    zoom = 1f
                    pan = Offset.Zero
                    notice = "Файл успішно перевірено та відкрито"
                } catch (failure: Exception) {
                    document = null
                    bitmap = null
                    image = null
                    fileName = null
                    error = failure.message ?: "Не вдалося прочитати SORN"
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
                    ) { Text(if (loading) "Читаю…" else "Відкрити .sorn") }
                    OutlinedButton(
                        onClick = {
                            val name = (fileName ?: "ornament.sorn").substringBeforeLast('.') + ".png"
                            exportDocument.launch(name)
                        },
                        enabled = bitmap != null && !loading
                    ) { Text("PNG") }
                }

                Card(
                    modifier = Modifier.weight(1f).fillMaxWidth(),
                    shape = RoundedCornerShape(22.dp),
                    colors = CardDefaults.cardColors(containerColor = Color(0xFFE7E3DC))
                ) {
                    Box(modifier = Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                        if (image != null) {
                            OrnamentCanvas(
                                image = image!!,
                                zoom = zoom,
                                pan = pan,
                                onTransform = { newZoom, newPan -> zoom = newZoom; pan = newPan },
                                modifier = Modifier.fillMaxSize().padding(8.dp)
                            )
                            Column(
                                modifier = Modifier.align(Alignment.BottomEnd).padding(12.dp),
                                horizontalAlignment = Alignment.End
                            ) {
                                OutlinedButton(onClick = { zoom = 1f; pan = Offset.Zero }) { Text("Скинути масштаб") }
                            }
                        } else {
                            Column(horizontalAlignment = Alignment.CenterHorizontally, modifier = Modifier.padding(28.dp)) {
                                Text("◇", fontSize = 56.sp, color = Color(0xFFB3262D))
                                Spacer(Modifier.height(10.dp))
                                Text("Тут з’явиться ваш орнамент", style = MaterialTheme.typography.titleMedium)
                                Text("Виберіть файл SORN у пам’яті телефону", color = Color(0xFF6F6A63), style = MaterialTheme.typography.bodyMedium)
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
                Text("Жести: щипок — масштаб · перетягування — переміщення", color = Color(0xFF77736E), style = MaterialTheme.typography.labelSmall)
            }
        }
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
