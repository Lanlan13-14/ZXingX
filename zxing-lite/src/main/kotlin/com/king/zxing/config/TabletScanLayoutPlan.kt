package com.king.zxing.config

import kotlin.math.max
import kotlin.math.min

/**
 * Pure geometry decisions for tablet scanner layout.
 * Android-free so the whole matrix is JVM-unit-testable without an emulator.
 *
 * Invariants guaranteed on every tablet window size (portrait, landscape,
 * freeform / split-screen):
 * 1. Viewfinder frame is centered horizontally and never overlaps the top bar.
 * 2. Tip label (when visible) sits below the viewfinder frame.
 * 3. Torch button sits below tip/frame and its bottom edge is strictly above
 *    the top of the switch-camera button (minimum gap guaranteed).
 * 4. Switch-camera button stays at bottom-center of the bounded viewport.
 *
 * Note on ViewfinderView (1.4.0) coordinate contract:
 * When `frameGravity == TOP` (mValue = 2), `initFrame` sets `topOffsets = framePaddingTop`.
 * Therefore [ScannerGeometry.frameTopPx] is the ABSOLUTE top Y of the frame inside
 * the viewport (passed straight to `setFramePaddingTop`), NOT a delta from center.
 */
object TabletScanLayoutPlan {

    /** Minimum available width (dp) for a bounded camera viewport. */
    const val MIN_VIEWPORT_WIDTH_DP = 600

    /** Minimum available height (dp) for a bounded camera viewport. */
    const val MIN_VIEWPORT_HEIGHT_DP = 480

    const val SWITCH_BOTTOM_MARGIN_DP = 28f
    const val SWITCH_BUTTON_SIZE_DP = 52f
    const val TORCH_BUTTON_SIZE_DP = 52f
    const val TOP_BAR_RESERVE_DP = 64f

    /** Extra safety gap above the switch-camera button (dp). */
    const val GAP_ABOVE_SWITCH_DP = 16f

    /** Tip label center distance below frame bottom (dp). */
    const val TIP_CENTER_OFFSET_DP = 28f

    /** Tip label half text height budget (dp). */
    const val TIP_HALF_HEIGHT_DP = 10f

    /** Gap between tip bottom and torch top (dp). */
    const val TIP_TO_TORCH_GAP_DP = 14f

    /** Gap between frame bottom and torch top when tip is hidden (dp). */
    const val FRAME_TO_TORCH_GAP_DP = 24f

    /** Outer gap between viewport content zone bottom and switch top (dp). */
    const val ZONE_BOTTOM_PAD_DP = 8f

    /** Viewport corner radius in dp. */
    const val VIEWPORT_CORNER_RADIUS_DP = 20f

    data class ViewportRect(
        val left: Int,
        val top: Int,
        val width: Int,
        val height: Int
    )

    data class ScannerGeometry(
        /** Absolute top Y (px, relative to viewport top) for setFramePaddingTop with FrameGravity.TOP. */
        val frameTopPx: Float,
        val frameWidthPx: Int,
        val frameHeightPx: Int,
        val tipCenterYPx: Float,
        val torchCenterYPx: Float,
        val switchCenterYPx: Float
    ) {
        val frameBottomPx: Float get() = frameTopPx + frameHeightPx
    }

    /**
     * Whether the scanner should use a bounded centered viewport inside the
     * available area. Phones always return false (fullscreen unchanged).
     */
    fun useBoundedViewport(
        isTablet: Boolean,
        windowWidthDp: Int,
        windowHeightDp: Int
    ): Boolean {
        if (!isTablet) return false
        return windowWidthDp >= MIN_VIEWPORT_WIDTH_DP &&
            windowHeightDp >= MIN_VIEWPORT_HEIGHT_DP
    }

    /**
     * Computes the centered camera viewport inside the available area
     * (which is already inset-adjusted by the caller). Keeps an aspect ratio
     * within [3:4, 4:3] on bounded viewports so a landscape 4:3 sensor isn't over-cropped.
     * When [bounded] is false, returns the full available area unchanged.
     */
    fun computeViewport(
        availWidthPx: Int,
        availHeightPx: Int,
        density: Float,
        bounded: Boolean
    ): ViewportRect {
        if (availWidthPx <= 0 || availHeightPx <= 0) {
            return ViewportRect(0, 0, max(0, availWidthPx), max(0, availHeightPx))
        }
        if (!bounded) {
            return ViewportRect(0, 0, availWidthPx, availHeightPx)
        }
        val densitySafe = if (density > 0f) density else 1f
        val marginPx = (20f * densitySafe).toInt()
        var width = max(1, availWidthPx - 2 * marginPx)
        var height = max(1, availHeightPx - 2 * marginPx)

        val aspect = width.toFloat() / height.toFloat()
        if (aspect > 4f / 3f) {
            width = (height * (4f / 3f)).toInt().coerceAtLeast(1)
        } else if (aspect < 3f / 4f) {
            height = (width * (4f / 3f)).toInt().coerceAtLeast(1)
        }

        val left = (availWidthPx - width) / 2
        val top = (availHeightPx - height) / 2
        return ViewportRect(left, top, width, height)
    }

    /**
     * Computes non-overlapping positions (in px, relative to viewport top-left).
     *
     * @param popularStyle true for full-screen/popular style (wide 4:3 rectangle),
     *        false for classic boxed viewfinder (square).
     * @param hasTipLabel true when a tip TextView is shown below the frame.
     */
    fun computeScannerGeometry(
        viewportWidthPx: Int,
        viewportHeightPx: Int,
        density: Float,
        hasTipLabel: Boolean,
        popularStyle: Boolean = false
    ): ScannerGeometry {
        val d = if (density > 0f) density else 1f
        val w = max(1, viewportWidthPx)
        val h = max(1, viewportHeightPx)

        val zoneTop = TOP_BAR_RESERVE_DP * d
        val switchMargin = SWITCH_BOTTOM_MARGIN_DP * d
        val switchSize = SWITCH_BUTTON_SIZE_DP * d
        val switchCenterY = h - switchMargin - switchSize / 2f
        val switchTop = h - switchMargin - switchSize

        val zoneBottom = switchTop - GAP_ABOVE_SWITCH_DP * d
        val zoneHeight = (zoneBottom - zoneTop).coerceAtLeast(120f * d)

        val tipBelow = if (hasTipLabel) {
            TIP_CENTER_OFFSET_DP * d + TIP_HALF_HEIGHT_DP * d + TIP_TO_TORCH_GAP_DP * d
        } else {
            FRAME_TO_TORCH_GAP_DP * d
        }
        val torchSize = TORCH_BUTTON_SIZE_DP * d
        val reservedBelowFrame = tipBelow + torchSize + ZONE_BOTTOM_PAD_DP * d
        val availableForFrame = (zoneHeight - reservedBelowFrame).coerceAtLeast(80f * d)

        if (popularStyle) {
            val maxW = min(w * 0.72f, 680f * d)
            val frameW = min(maxW, availableForFrame * (4f / 3f)).toInt().coerceAtLeast(1)
            val frameH = min(frameW * 0.75f, availableForFrame).toInt().coerceAtLeast(1)
            val effectiveBlockH = frameH + reservedBelowFrame
            val frameTop = zoneTop + ((zoneHeight - effectiveBlockH) / 2f).coerceAtLeast(0f)
            val tipCenterY = frameTop + frameH + TIP_CENTER_OFFSET_DP * d
            val torchCenterY = frameTop + frameH + tipBelow + torchSize / 2f
            return ScannerGeometry(
                frameTopPx = frameTop,
                frameWidthPx = frameW,
                frameHeightPx = frameH,
                tipCenterYPx = tipCenterY,
                torchCenterYPx = torchCenterY,
                switchCenterYPx = switchCenterY
            )
        }

        val maxSideByWidth = min(w * 0.56f, 360f * d)
        val side = min(maxSideByWidth, availableForFrame).coerceAtLeast(60f * d).toInt()
        val blockHeight = side + reservedBelowFrame
        val frameTop = zoneTop + ((zoneHeight - blockHeight) / 2f).coerceAtLeast(0f)

        val tipCenterY = frameTop + side + TIP_CENTER_OFFSET_DP * d
        val torchCenterY = frameTop + side + tipBelow + torchSize / 2f

        return ScannerGeometry(
            frameTopPx = frameTop,
            frameWidthPx = side,
            frameHeightPx = side,
            tipCenterYPx = tipCenterY,
            torchCenterYPx = torchCenterY,
            switchCenterYPx = switchCenterY
        )
    }
}
