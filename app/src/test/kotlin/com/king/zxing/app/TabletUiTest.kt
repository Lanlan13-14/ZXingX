package com.king.zxing.app

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class TabletUiTest {

    @Test
    fun phoneNeverUsesTwoPane() {
        assertFalse(TabletUi.shouldUseTwoPane(isTablet = false, widthDp = 1000f, heightDp = 700f))
    }

    @Test
    fun tabletLandscapeWideEnoughUsesTwoPane() {
        assertTrue(TabletUi.shouldUseTwoPane(isTablet = true, widthDp = 1180f, heightDp = 820f))
        assertTrue(TabletUi.shouldUseTwoPane(isTablet = true, widthDp = 1280f, heightDp = 800f))
    }

    @Test
    fun tabletPortraitDoesNotUseTwoPaneBelowWidthThreshold() {
        // 800dp portrait width < 840dp -> single column (matches layout-w600dp vs layout-w840dp)
        assertFalse(TabletUi.shouldUseTwoPane(isTablet = true, widthDp = 800f, heightDp = 1280f))
    }

    @Test
    fun narrowSplitWindowDoesNotUseTwoPane() {
        assertFalse(TabletUi.shouldUseTwoPane(isTablet = true, widthDp = 600f, heightDp = 1100f))
    }

    @Test
    fun clampedContentWidthRespectsBothParentAndMax() {
        assertEquals(640, TabletUi.clampedContentWidthPx(availableWidthPx = 1280, maxWidthPx = 640))
        assertEquals(500, TabletUi.clampedContentWidthPx(availableWidthPx = 500, maxWidthPx = 640))
        // Before parent is measured (availableWidthPx == 0), fall back to maxWidthPx rather than 0.
        assertEquals(640, TabletUi.clampedContentWidthPx(availableWidthPx = 0, maxWidthPx = 640))
    }
}
