package com.togetherkeep.android.features.todos.presentation

import android.Manifest
import android.widget.Button
import android.view.View
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat
import com.togetherkeep.android.R
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.width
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
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.content.ContextCompat
import kotlin.math.roundToInt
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

/**
 * 设计稿 `.qr`：168dp 白卡、圆角 12、1dp / 6dp 投影、内边距 10dp；模块用整数像素画在 148dp 里并居中。
 */
@Composable
internal fun InviteQrImage(code: String, modifier: Modifier = Modifier) {
    val matrix = remember(code) { InviteQr.matrix(code) } ?: return
    Canvas(modifier.size(168.dp)
        .shadow(2.dp, RoundedCornerShape(12.dp), ambientColor = Color(0x16000000), spotColor = Color(0x16000000))
        .clip(RoundedCornerShape(12.dp)).background(Color.White).padding(10.dp)
        .semantics { contentDescription = "协作邀请二维码" }) {
        val module = (size.minDimension.toInt() / matrix.width).toFloat()
        val left = ((size.width - matrix.width * module) / 2).roundToInt()
        val top = ((size.height - matrix.height * module) / 2).roundToInt()
        for (y in 0 until matrix.height) {
            for (x in 0 until matrix.width) {
                if (matrix[x, y]) drawRect(Color(0xff211d17), Offset(left + x * module, top + y * module), Size(module, module))
            }
        }
    }
}

/**
 * 设计稿 `.mini`：1dp 边线，12.5px / 620，手机规则下最小高 44dp。
 * 识别成功只回填邀请码并提示核对范围；相机不可用时通过 [onUnavailable] 交给加入页顶部横幅。
 * [hint] 是设计稿里紧跟按钮的那段说明，扫码结果提示排在它后面。
 */
@Composable
internal fun InviteScanButton(onCode: (String) -> Unit, onUnavailable: (String) -> Unit = {},
                              hint: @Composable () -> Unit = {}) {
    val context = LocalContext.current
    var feedback by rememberSaveable { mutableStateOf("") }
    val scanner = rememberLauncherForActivityResult(ScanContract()) { result ->
        val contents = result.contents
        val code = contents?.let(InviteQr::read)
        when {
            contents == null -> feedback = "扫描已结束，可重试或手动输入邀请码。"
            code == null -> feedback = "未识别为 TogetherKeep 邀请，请重扫或手动输入邀请码。"
            else -> {
                onCode(code)
                feedback = "已识别邀请码，请核对共享范围"
            }
        }
    }
    val scan = {
        feedback = ""
        scanner.launch(ScanOptions().setDesiredBarcodeFormats(ScanOptions.QR_CODE)
            .setCaptureActivity(InviteCaptureActivity::class.java).setBeepEnabled(false))
    }
    val permission = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        // 设计稿「相机不可用」只有一种回退提示（没有可用相机 / 未授权），与 iOS、鸿蒙一致，交给加入页顶部横幅。
        if (granted) scan() else onUnavailable("当前设备没有可用相机，请手动输入邀请码。")
    }
    ExactSize {
        OutlinedButton(onClick = {
            when {
                !context.packageManager.hasSystemFeature(PackageManager.FEATURE_CAMERA_ANY) ->
                    onUnavailable("当前设备没有可用相机，请手动输入邀请码。")
                ContextCompat.checkSelfPermission(context, Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED -> scan()
                else -> permission.launch(Manifest.permission.CAMERA)
            }
        }, modifier = Modifier.fillMaxWidth().defaultMinSize(minHeight = 44.dp), shape = RoundedCornerShape(10.dp),
            contentPadding = PaddingValues(horizontal = 12.dp),
            border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant),
            colors = ButtonDefaults.outlinedButtonColors(containerColor = MaterialTheme.colorScheme.background,
                contentColor = MaterialTheme.colorScheme.onSurface)) {
            Icon(painterResource(R.drawable.ic_camera), null, Modifier.size(14.dp))
            Spacer(Modifier.width(5.dp))
            Text("扫描邀请二维码", fontSize = 12.5.sp, lineHeight = 20.sp, fontWeight = FontWeight(620), letterSpacing = 0.sp)
        }
    }
    hint()
    if (feedback.isNotEmpty()) Hint(feedback)
}
