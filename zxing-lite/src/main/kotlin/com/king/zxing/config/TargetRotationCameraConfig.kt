package com.king.zxing.config

import androidx.camera.core.CameraSelector
import androidx.camera.core.ImageAnalysis
import androidx.camera.core.Preview
import com.king.camera.scan.config.CameraConfig

/**
 * Wraps another [CameraConfig] (Adaptive or Minimal) and stamps the current
 * display rotation onto both [Preview] and [ImageAnalysis].
 *
 * CameraScan 1.5.0 never sets `targetRotation` on its use-case builders, so
 * CameraX falls back to ROTATION_0 even when the tablet display is rotated to
 * 90° / 180° / 270°. Setting targetRotation to the real display rotation keeps
 * PreviewView aspect-ratio math and ImageProxy rotationDegrees aligned with
 * what the user actually sees in portrait and landscape.
 */
open class TargetRotationCameraConfig(
    private val delegate: CameraConfig,
    private val targetRotation: Int
) : CameraConfig() {

    override fun options(builder: CameraSelector.Builder): CameraSelector {
        return delegate.options(builder)
    }

    override fun options(builder: Preview.Builder): Preview {
        delegate.options(builder)
        builder.setTargetRotation(targetRotation)
        return builder.build()
    }

    override fun options(builder: ImageAnalysis.Builder): ImageAnalysis {
        delegate.options(builder)
        builder.setTargetRotation(targetRotation)
        return builder.build()
    }
}
