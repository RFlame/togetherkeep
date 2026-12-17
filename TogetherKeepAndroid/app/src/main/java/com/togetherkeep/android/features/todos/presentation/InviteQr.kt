package com.togetherkeep.android.features.todos.presentation

import android.Manifest
import android.widget.Button
import android.view.View
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat
import com.togetherkeep.android.R
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.shape.RoundedCornerShape
import com.journeyapps.barcodescanner.CaptureActivity
import com.journeyapps.barcodescanner.DecoratedBarcodeView
import android.content.pm.PackageManager
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.size
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Icon
import androidx.compose.material3.ButtonDefaults
import androidx.compose.foundation.layout.padding
import androidx.compose.ui.res.painterResource
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.content.ContextCompat
import com.google.zxing.BarcodeFormat
import com.google.zxing.EncodeHintType
import com.google.zxing.qrcode.QRCodeWriter
import com.google.zxing.qrcode.decoder.ErrorCorrectionLevel
import com.journeyapps.barcodescanner.ScanContract
import com.journeyapps.barcodescanner.ScanOptions

class InviteCaptureActivity : CaptureActivity() {
    override fun initializeContent(): DecoratedBarcodeView {
        setContentView(R.layout.invite_scanner)
        findViewById<Button>(R.id.manual_input).setOnClickListener { finish() }
        findViewById<Button>(R.id.cancel_scan).setOnClickListener { finish() }
        val scanner = findViewById<DecoratedBarcodeView>(R.id.invite_camera)
        findViewById<View>(R.id.scan_window).clipToOutline = true
        scanner.statusView?.visibility = View.GONE
        scanner.viewFinder.visibility = View.GONE
        val container = findViewById<View>(R.id.scan_container)
        val gap = container.paddingLeft
        ViewCompat.setOnApplyWindowInsetsListener(container) { view, insets ->
            val safe = insets.getInsets(WindowInsetsCompat.Type.systemBars() or WindowInsetsCompat.Type.displayCutout())
            view.setPadding(gap + safe.left, gap + safe.top, gap + safe.right, gap + safe.bottom)
            insets
        }
        return scanner
    }
}

internal object InviteQr {
    private const val prefix = "togetherkeep://invite/"
    private val codeFormat = Regex("[0-9A-Fa-f]{16}")

    fun read(text: String): String? {
        if (!text.startsWith(prefix)) return null
        return text.substring(prefix.length).takeIf(codeFormat::matches)?.uppercase()
    }

    fun matrix(code: String) = code.takeIf(codeFormat::matches)?.let {
        QRCodeWriter().encode(prefix + it.uppercase(), BarcodeFormat.QR_CODE, 0, 0,
            mapOf(EncodeHintType.MARGIN to 4, EncodeHintType.ERROR_CORRECTION to ErrorCorrectionLevel.M))
    }
}

@Composable
internal fun InviteQrImage(code: String, modifier: Modifier = Modifier) {
    val matrix = remember(code) { InviteQr.matrix(code) } ?: return
    Canvas(modifier.size(196.dp).semantics { contentDescription = "协作邀请二维码" }) {
        drawRect(Color.White)
        val module = (size.minDimension.toInt() / matrix.width).toFloat()
        val left = ((size.width - matrix.width * module) / 2).toInt()
        val top = ((size.height - matrix.height * module) / 2).toInt()
        for (y in 0 until matrix.height) {
            for (x in 0 until matrix.width) {
                if (matrix[x, y]) drawRect(Color.Black, Offset(left + x * module, top + y * module), Size(module, module))
            }
        }
    }
}

@Composable
internal fun InviteScanButton(onCode: (String) -> Unit) {
    val context = LocalContext.current
    var feedback by rememberSaveable { mutableStateOf("") }
    val scanner = rememberLauncherForActivityResult(ScanContract()) { result ->
        val contents = result.contents
        val code = contents?.let(InviteQr::read)
        feedback = when {
            contents == null -> "扫描已结束，可重试或手动输入邀请码。"
            code == null -> "未识别为相互记邀请，请重扫或手动输入邀请码。"
            else -> {
                onCode(code)
                "已识别邀请码，点击「确认加入」接受邀请。"
            }
        }
    }
    val scan = {
        scanner.launch(ScanOptions().setDesiredBarcodeFormats(ScanOptions.QR_CODE)
            .setCaptureActivity(InviteCaptureActivity::class.java).setBeepEnabled(false))
    }
    val permission = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        if (granted) scan() else feedback = "未获得相机权限，可手动输入邀请码。"
    }
    OutlinedButton(onClick = {
        when {
            !context.packageManager.hasSystemFeature(PackageManager.FEATURE_CAMERA_ANY) ->
                feedback = "此设备没有可用相机，可手动输入邀请码。"
            ContextCompat.checkSelfPermission(context, Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED -> scan()
            else -> permission.launch(Manifest.permission.CAMERA)
        }
    }, modifier = Modifier.fillMaxWidth(), shape = RoundedCornerShape(10.dp),
        border = androidx.compose.foundation.BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant),
        colors = ButtonDefaults.outlinedButtonColors(contentColor = MaterialTheme.colorScheme.onSurface)) {
        Icon(painterResource(R.drawable.ic_camera), null, Modifier.padding(end = 5.dp).size(16.dp))
        Text("扫描邀请二维码", fontSize = 13.sp, fontWeight = androidx.compose.ui.text.font.FontWeight.Bold)
    }
    if (feedback.isNotEmpty()) Text(feedback, style = MaterialTheme.typography.bodySmall)
}
