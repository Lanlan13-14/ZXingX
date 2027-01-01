/*
 * Copyright (C) 2018 Jenly Yu
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *      http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */
package com.king.zxing.app

import android.annotation.SuppressLint
import android.content.Intent
import android.content.pm.ActivityInfo
import android.net.Uri
import android.os.Bundle
import android.provider.MediaStore
import android.util.Log
import android.view.View
import android.view.ViewGroup
import androidx.activity.result.ActivityResultLauncher
import androidx.activity.result.contract.ActivityResultContracts
import androidx.appcompat.app.AppCompatActivity
import androidx.lifecycle.lifecycleScope
import com.king.camera.scan.CameraScan
import com.king.logx.LogX
import com.king.zxing.util.CodeUtils
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * 扫码示例
 *
 * @author <a href="mailto:jenly1314@gmail.com">Jenly</a>
 * <p>
 * <a href="https://github.com/jenly1314">Follow me</a>
 */
class MainActivity : AppCompatActivity() {

    private lateinit var scanLauncher: ActivityResultLauncher<Intent>
    private lateinit var photoPickerLauncher: ActivityResultLauncher<String>
    private lateinit var resultLauncher: ActivityResultLauncher<Intent>

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Leave tablets to the system; only the opaque phone launcher requests portrait.
        if (!TabletUi.isTablet(this) && requestedOrientation != ActivityInfo.SCREEN_ORIENTATION_PORTRAIT) {
            requestedOrientation = ActivityInfo.SCREEN_ORIENTATION_PORTRAIT
        }
        setContentView(R.layout.activity_main)
        if (TabletUi.isTablet(this)) {
            val content = findViewById<View>(R.id.homeContent)
            // layout-w840dp 双列首页自带外层 constraintWidth_max 限宽居中，
            // 只有窄于 840dp 的平板（命中 layout/activity_main.xml）才需要运行时列宽限制。
            val inConstraintScroll = (content.parent as? View)?.parent is androidx.constraintlayout.widget.ConstraintLayout
            if (!inConstraintScroll) {
                TabletUi.applyMaxWidth(content, R.dimen.tablet_home_max_width)
                applyTabletHomeMargins()
            }
        }

        resultLauncher = registerForActivityResult(
            ActivityResultContracts.StartActivityForResult()
        ) { /* result page is terminal UI; no further action required */ }

        scanLauncher = registerForActivityResult(
            ActivityResultContracts.StartActivityForResult()
        ) { result ->
            if (result.resultCode == RESULT_OK) {
                val text = CameraScan.parseScanResult(result.data)
                openScanResult(text)
            }
        }

        photoPickerLauncher = registerForActivityResult(
            ActivityResultContracts.GetContent(),
            ::parsePhoto
        )
    }

    /**
     * 平板首页：给限宽居中后的内容列左右留出呼吸边距，并在横屏/竖屏切换时自适应重算。
     */
    private fun applyTabletHomeMargins() {
        val content = findViewById<View>(R.id.homeContent)
        val marginH = resources.getDimensionPixelSize(R.dimen.space_12)
        val padTop = resources.getDimensionPixelSize(R.dimen.space_24)
        content.setPadding(content.paddingStart, padTop, content.paddingEnd, content.paddingBottom)
        val lp = content.layoutParams as? ViewGroup.MarginLayoutParams
        if (lp != null) {
            lp.marginStart = marginH
            lp.marginEnd = marginH
            content.layoutParams = lp
        }
    }

    private fun openScanResult(text: String?) {
        val content = text.orEmpty()
        if (PaymentQrRouter.openIfPaymentQr(this, content)) return
        resultLauncher.launch(ScanResultActivity.createIntent(this, content))
    }

    private fun parsePhoto(uri: Uri?) {
        if (uri == null) {
            LogX.w("uri is null.")
            return
        }
        lifecycleScope.launch {
            try {
                val result = withContext(Dispatchers.IO) {
                    @Suppress("DEPRECATION")
                    val bitmap = MediaStore.Images.Media.getBitmap(contentResolver, uri)
                    CodeUtils.parseCode(bitmap)
                }
                Log.d(TAG, "result:$result")
                openScanResult(result)
            } catch (e: Exception) {
                LogX.w(e)
            }
        }
    }

    private fun startScan(cls: Class<*>) {
        // Custom ActivityOptions transitions suppress the system predictive-back preview.
        scanLauncher.launch(Intent(this, cls))
    }

    private fun startGenerateCodeActivity(isQRCode: Boolean, title: String) {
        val intent = Intent(this, CodeActivity::class.java).apply {
            putExtra(KEY_IS_QR_CODE, isQRCode)
            putExtra(KEY_TITLE, title)
        }
        startActivity(intent)
    }

    @SuppressLint("NonConstantResourceId")
    fun onClick(v: View) {
        when (v.id) {
            R.id.btnMultiFormat -> startScan(MultiFormatScanActivity::class.java)
            R.id.btnQRCode -> startScan(QRCodeScanActivity::class.java)
            R.id.btnFullQRCode -> startScan(FullScreenQRCodeScanActivity::class.java)
            R.id.btnPickPhoto -> photoPickerLauncher.launch("image/*")
            R.id.btnGenerateQrCode -> startGenerateCodeActivity(
                true,
                getString(R.string.action_generate_qr)
            )
            R.id.btnGenerateBarcode -> startGenerateCodeActivity(
                false,
                getString(R.string.action_generate_barcode)
            )
        }
    }

    companion object {
        private const val TAG = "MainActivity"
        const val KEY_TITLE = "key_title"
        const val KEY_IS_QR_CODE = "key_code"
    }
}
