package com.king.zxing

import com.king.zxing.config.TabletScanLayoutPlan
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Pure JVM tests for tablet scanner HUD geometry (with FrameGravity.TOP absolute top contract).
 */
class TabletScanLayoutPlanTest {

    @Test
    fun phoneNeverUsesBoundedViewport() {
        assertFalse(TabletScanLayoutPlan.useBoundedViewport(false, 1080, 2400))
        assertFalse(TabletScanLayoutPlan.useBoundedViewport(false, 1920, 1080))
    }

    @Test
    fun tabletPortraitAndLandscapeUseBoundedViewport() {
        assertTrue(TabletScanLayoutPlan.useBoundedViewport(true, 800, 1280))
        assertTrue(TabletScanLayoutPlan.useBoundedViewport(true, 1280, 800))
        assertFalse(TabletScanLayoutPlan.useBoundedViewport(true, 360, 1200))
        assertFalse(TabletScanLayoutPlan.useBoundedViewport(true, 1200, 300))
    }

    @Test
    fun viewportIsCenteredAndAspectConstrained() {
        val rect = TabletScanLayoutPlan.computeViewport(2560, 1600, 2f, bounded = true)
        assertTrue(rect.width <= 2560 && rect.height <= 1600)
        assertEquals(2560 - (rect.left + rect.width), rect.left)
        assertEquals(1600 - (rect.top + rect.height), rect.top)
        val aspect = rect.width.toFloat() / rect.height.toFloat()
        assertTrue(aspect <= 4f / 3f + 0.01f)
        assertTrue(aspect >= 3f / 4f - 0.01f)

        val full = TabletScanLayoutPlan.computeViewport(1200, 700, 2f, bounded = false)
        assertEquals(0, full.left)
        assertEquals(1200, full.width)
        assertEquals(700, full.height)
    }

    @Test
    fun hudElementsNeverOverlapAcrossMatrixOfTabletSizes() {
        val sizes = listOf(
            1800 to 1400,
            1400 to 1800,
            2400 to 1600,
            1600 to 2400,
            1200 to 1200,
            1500 to 1100,
            900 to 1600,
            2048 to 800
        )
        val d = 2f
        for ((w, h) in sizes) {
            for (hasTip in listOf(false, true)) {
                for (popular in listOf(false, true)) {
                    val geo = TabletScanLayoutPlan.computeScannerGeometry(
                        viewportWidthPx = w,
                        viewportHeightPx = h,
                        density = d,
                        hasTipLabel = hasTip,
                        popularStyle = popular
                    )

                    assertTrue(
                        "frameTop >= top bar reserve ($w x $h, tip=$hasTip, pop=$popular)",
                        geo.frameTopPx >= TabletScanLayoutPlan.TOP_BAR_RESERVE_DP * d - 1f
                    )
                    assertTrue(geo.frameWidthPx > 0 && geo.frameHeightPx > 0)

                    val torchHalf = TabletScanLayoutPlan.TORCH_BUTTON_SIZE_DP * d / 2f
                    val torchTop = geo.torchCenterYPx - torchHalf
                    assertTrue(
                        "torch below frame ($w x $h, tip=$hasTip, pop=$popular)",
                        torchTop >= geo.frameBottomPx - 0.5f
                    )

                    val switchHalf = TabletScanLayoutPlan.SWITCH_BUTTON_SIZE_DP * d / 2f
                    val switchTop = geo.switchCenterYPx - switchHalf
                    assertTrue(
                        "switch below torch ($w x $h, tip=$hasTip, pop=$popular)",
                        switchTop >= geo.torchCenterYPx + torchHalf - 0.5f
                    )
                    assertTrue("switch inside viewport bottom", switchTop + switchHalf * 2f <= h + 1f)

                    if (hasTip) {
                        val tipHalf = TabletScanLayoutPlan.TIP_HALF_HEIGHT_DP * d
                        assertTrue("tip below frame", geo.tipCenterYPx - tipHalf >= geo.frameBottomPx - 1f)
                        assertTrue("tip above torch", geo.tipCenterYPx + tipHalf <= torchTop + 1f)
                    }
                }
            }
        }
    }

    @Test
    fun popularFrameIsWiderThanClassicFrameOnWideViewport() {
        val classic = TabletScanLayoutPlan.computeScannerGeometry(1800, 1400, 2f, true, popularStyle = false)
        val popular = TabletScanLayoutPlan.computeScannerGeometry(1800, 1400, 2f, false, popularStyle = true)
        assertEquals(classic.frameWidthPx, classic.frameHeightPx)
        assertTrue(popular.frameWidthPx > classic.frameWidthPx)
        assertTrue(popular.frameWidthPx > popular.frameHeightPx)
    }
}
