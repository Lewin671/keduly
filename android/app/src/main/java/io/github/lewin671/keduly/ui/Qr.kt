// QR codes both ways: the camera scanner, and drawing a code for another device to scan.
package io.github.lewin671.keduly.ui

import android.Manifest
import android.content.pm.PackageManager
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.core.content.ContextCompat
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.google.zxing.BarcodeFormat
import com.google.zxing.EncodeHintType
import com.google.zxing.qrcode.QRCodeWriter
import com.google.zxing.qrcode.decoder.ErrorCorrectionLevel
import com.journeyapps.barcodescanner.ScanContract
import com.journeyapps.barcodescanner.ScanOptions

/**
 * Returns a function that opens the camera scanner; [onText] gets what a QR code held. The camera
 * permission is asked here first, so a refusal reaches [onDenied] in the app's own words instead of
 * the scanner's message about a broken camera. Cancelling the scanner calls nothing.
 */
@Composable
fun rememberQrScanner(prompt: String, onDenied: () -> Unit, onText: (String) -> Unit): () -> Unit {
    val context = LocalContext.current
    val latestText = rememberUpdatedState(onText)
    val latestDenied = rememberUpdatedState(onDenied)
    val options = ScanOptions()
        .setDesiredBarcodeFormats(ScanOptions.QR_CODE)
        .setPrompt(prompt)
        .setBeepEnabled(false)
        .setOrientationLocked(false)
    val scanner = rememberLauncherForActivityResult(ScanContract()) { result -> result.contents?.let { latestText.value(it) } }
    val permission = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        if (granted) scanner.launch(options) else latestDenied.value()
    }
    return {
        if (ContextCompat.checkSelfPermission(context, Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED) scanner.launch(options)
        else permission.launch(Manifest.permission.CAMERA)
    }
}

/** A QR code of [text]: always dark on white with the standard 4-module quiet zone, in both themes, so any camera reads it. */
@Composable
fun QrCode(text: String, modifier: Modifier = Modifier, size: Dp = 220.dp) {
    val matrix = remember(text) {
        QRCodeWriter().encode(text, BarcodeFormat.QR_CODE, 0, 0, mapOf(EncodeHintType.MARGIN to 4, EncodeHintType.ERROR_CORRECTION to ErrorCorrectionLevel.M))
    }
    Canvas(modifier.clip(RoundedCornerShape(12.dp)).background(Color.White).size(size).testTag("qr-code")) {
        val cell = this.size.width / matrix.width
        for (y in 0 until matrix.height) for (x in 0 until matrix.width) {
            // Cells overlap by a hair so no seams show between them.
            if (matrix[x, y]) drawRect(Color.Black, Offset(x * cell, y * cell), Size(cell + 0.5f, cell + 0.5f))
        }
    }
}
