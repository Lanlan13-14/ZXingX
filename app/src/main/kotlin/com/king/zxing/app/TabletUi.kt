package com.king.zxing.app

import android.app.Activity
import android.content.pm.ActivityInfo
import android.graphics.Outline
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.view.ViewOutlineProvider
import android.widget.FrameLayout
import android.widget.LinearLayout
import androidx.appcompat.app.AppCompatActivity
import androidx.constraintlayout.widget.ConstraintLayout
import androidx.coordinatorlayout.widget.CoordinatorLayout
import kotlin.math.max
import kotlin.math.min

/**
 * 平板（sw600dp）适配：
 * - 手机保持清单里的竖屏锁定；平板通过 [installEarlyOrientation] 在
 *   `super.onCreate` 执行 framework `Activity.onCreate` **之前**（AndroidX
 *   `addOnContextAvailableListener` 回调）即声明 `FULL_SENSOR` 非固定方向，
 *   避开大屏兼容策略（AppCompatOrientationPolicy / Camera Compat）对
 *   “Manifest 固定 portrait 却运行时再改方向”的忽略与强制竖屏 letterbox。
 * - 大屏上把内容列限制到可读宽度并居中；宽度按**父容器实际可用宽度**计算，
 *   而不是整块物理屏幕 `displayMetrics.widthPixels`，因此在分屏、自由窗口、
 *   平板竖屏、平板横屏下都不会超宽或偏右。
 * - 生成页在宽屏（默认 >=840dp 且横向）支持左右双栏：左输入、右预览。
 */
object TabletUi {

    /** 兼容保留：结果页等内容列默认最大宽度（dp）。 */
    const val CONTENT_MAX_WIDTH_DP = 680

    /** 生成页双栏排布的最小可用宽度（dp）。 */
    const val GENERATOR_TWO_PANE_MIN_WIDTH_DP = 840

    /** 生成页双栏排布的最小宽高比（宽 / 高）。 */
    const val GENERATOR_TWO_PANE_MIN_ASPECT = 1.15f

    fun isTablet(activity: Activity): Boolean =
        activity.resources.getBoolean(R.bool.is_tablet)

    /**
     * 纯函数：判断给定窗口尺寸下是否启用左右双栏布局。
     * 拆成纯函数便于 JVM 单测覆盖横屏、竖屏、窄分屏等矩阵。
     */
    fun shouldUseTwoPane(
        isTablet: Boolean,
        widthDp: Float,
        heightDp: Float,
        minWidthDp: Int = GENERATOR_TWO_PANE_MIN_WIDTH_DP
    ): Boolean {
        if (!isTablet || heightDp <= 0f) return false
        return widthDp >= minWidthDp && widthDp / heightDp >= GENERATOR_TWO_PANE_MIN_ASPECT
    }

    /**
     * 纯函数：计算限宽居中后的实际像素宽度。
     * 当父容器比 maxWidthPx 窄（分屏/平行视界/手机）时返回完整可用宽度。
     */
    fun clampedContentWidthPx(availableWidthPx: Int, maxWidthPx: Int): Int {
        if (availableWidthPx <= 0 || maxWidthPx <= 0) return max(0, maxWidthPx)
        return min(availableWidthPx, maxWidthPx)
    }

    /**
     * 在 Activity `onCreate` 的最开头（`super.onCreate` 之前）调用。
     * 借助 ComponentActivity 的 `OnContextAvailableListener`，在 framework
     * `Activity.onCreate` 配置 Window / 方向前同步写入非固定方向。
     */
    fun installEarlyOrientation(activity: AppCompatActivity) {
        activity.addOnContextAvailableListener {
            applyPreCreateOrientation(activity)
        }
    }

    /**
     * 在平板上请求非固定方向，让 WMS 在首次方向决策前就放行横竖屏与全窗口；
     * 手机显式维持竖屏锁定。幂等：方向已相同时不重复调用 setRequestedOrientation。
     */
    fun applyPreCreateOrientation(activity: Activity) {
        val tablet = activity.resources.getBoolean(R.bool.is_tablet)
        val target = if (tablet) {
            ActivityInfo.SCREEN_ORIENTATION_FULL_SENSOR
        } else {
            ActivityInfo.SCREEN_ORIENTATION_PORTRAIT
        }
        runCatching {
            if (activity.requestedOrientation != target) {
                activity.requestedOrientation = target
            }
        }
    }

    /** 兼容旧调用点：在 onCreate 中再次确认方向。 */
    fun applyOrientation(activity: Activity) {
        applyPreCreateOrientation(activity)
    }

    /** 按 dimen 资源限制最大宽度并水平居中（仅平板生效）。 */
    fun applyMaxWidth(view: View, maxWidthDimenRes: Int) {
        val context = view.context
        if (!context.resources.getBoolean(R.bool.is_tablet)) return
        val maxWidthPx = context.resources.getDimensionPixelSize(maxWidthDimenRes)
        constrainAndCenter(view, maxWidthPx)
    }

    /**
     * 兼容旧签名：按 dp 限制最大宽度并居中（仅平板生效）。
     * 实际可用宽度取父容器实测宽度，避免用整块物理屏幕宽度导致分屏下超宽。
     */
    @JvmOverloads
    fun applyContentWidth(activity: Activity, view: View, maxWidthDp: Int = CONTENT_MAX_WIDTH_DP) {
        if (!isTablet(activity)) return
        val maxWidthPx = (maxWidthDp * activity.resources.displayMetrics.density).toInt()
        constrainAndCenter(view, maxWidthPx)
    }

    /**
     * 把 [view] 的宽度约束为 min(父容器可用宽, maxWidthPx) 并水平居中。
     * 支持 ConstraintLayout（0dp + constrainedWidth / 固定宽度居中）、
     * LinearLayout、FrameLayout、CoordinatorLayout（gravity 居中）。
     */
    private fun constrainAndCenter(view: View, maxWidthPx: Int) {
        val update: () -> Unit = {
            val lp = view.layoutParams
            if (lp != null) {
                val margins = if (lp is ViewGroup.MarginLayoutParams) {
                    lp.leftMargin + lp.rightMargin
                } else {
                    0
                }
                val parentView = view.parent as? View
                val parentInnerWidth = parentView?.let {
                    (it.width - it.paddingLeft - it.paddingRight - margins).coerceAtLeast(0)
                } ?: 0

                val targetWidth = if (parentInnerWidth > 0) {
                    clampedContentWidthPx(parentInnerWidth, maxWidthPx)
                } else {
                    maxWidthPx
                }

                var changed = false
                when (lp) {
                    is ConstraintLayout.LayoutParams -> {
                        lp.horizontalBias = 0.5f
                        // 宽度固定为像素值后 ConstraintLayout 按双侧约束 + bias 自动居中；
                        // 当父容器变窄（旋转/分屏）时由下方监听重算 targetWidth。
                        if (lp.width != targetWidth) {
                            lp.width = targetWidth
                            changed = true
                        }
                    }
                    is LinearLayout.LayoutParams -> {
                        if (lp.width != targetWidth || lp.gravity != Gravity.CENTER_HORIZONTAL) {
                            lp.width = targetWidth
                            lp.gravity = Gravity.CENTER_HORIZONTAL
                            changed = true
                        }
                    }
                    is CoordinatorLayout.LayoutParams -> {
                        if (lp.width != targetWidth || lp.gravity != Gravity.CENTER_HORIZONTAL) {
                            lp.width = targetWidth
                            lp.gravity = Gravity.CENTER_HORIZONTAL
                            changed = true
                        }
                    }
                    is FrameLayout.LayoutParams -> {
                        if (lp.width != targetWidth || lp.gravity != Gravity.CENTER_HORIZONTAL) {
                            lp.width = targetWidth
                            lp.gravity = Gravity.CENTER_HORIZONTAL
                            changed = true
                        }
                    }
                    else -> {
                        if (lp.width != targetWidth) {
                            lp.width = targetWidth
                            changed = true
                        }
                    }
                }
                if (changed) view.layoutParams = lp
            }
        }

        (view.parent as? View)?.addOnLayoutChangeListener { v, left, _, right, _, oldLeft, _, oldRight, _ ->
            if (right - left != oldRight - oldLeft) {
                update()
            }
        }
        view.post { update() }
        update()
    }

    /** 为平板扫码视口设置圆角裁剪轮廓。 */
    fun applyRoundedOutline(view: View, radiusDp: Float) {
        val radiusPx = radiusDp * view.resources.displayMetrics.density
        view.outlineProvider = object : ViewOutlineProvider() {
            override fun getOutline(v: View, outline: Outline) {
                if (radiusPx > 0f && v.width > 0 && v.height > 0) {
                    outline.setRoundRect(0, 0, v.width, v.height, radiusPx)
                } else {
                    outline.setRect(0, 0, v.width, v.height)
                }
            }
        }
        view.clipToOutline = radiusPx > 0f
        view.invalidateOutline()
    }
}
