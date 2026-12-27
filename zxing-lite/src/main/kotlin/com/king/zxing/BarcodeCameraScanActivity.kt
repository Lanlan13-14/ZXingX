package com.king.zxing

import android.Manifest
import android.content.pm.ActivityInfo
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.view.View
import android.view.animation.AccelerateInterpolator
import android.view.animation.DecelerateInterpolator
import android.widget.FrameLayout
import android.widget.TextView
import android.widget.Toast
import androidx.annotation.IdRes
import androidx.camera.core.CameraSelector
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.camera.view.PreviewView
import androidx.core.content.ContextCompat
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat
import androidx.lifecycle.Observer
import com.google.zxing.Result
import com.king.camera.scan.BaseCameraScanActivity
import com.king.camera.scan.CameraScan
import com.king.camera.scan.analyze.Analyzer
import com.king.view.viewfinderview.ViewfinderView
import com.king.zxing.analyze.MultiFormatAnalyzer
import com.king.zxing.config.CameraFacingPlan
import com.king.zxing.config.CameraSwitchTiming
import com.king.zxing.config.FillLightPlan
import com.king.zxing.config.LogicalMultiCameraConfig
import com.king.zxing.config.MinimalCameraConfig
import com.king.zxing.config.TabletScanLayoutPlan
import com.king.zxing.config.TargetRotationCameraConfig
import com.king.zxing.gesture.EdgeSwipeBackController
import kotlin.math.roundToInt

/**
 * 基于 ZXing 实现的扫码识别 - 相机扫描基类。
 *
 * Uses the standard CameraX logical camera and CameraScan's native pinch zoom.
 * CameraControl.setZoomRatio() is delegated to the device camera HAL; this library
 * does not enumerate, guess, or explicitly bind physical camera IDs.
 *
 * Features layered on top of CameraScan:
 *
 * 1. Front/back switching: layouts may contain an `ivSwitchCamera` view (bottom
 *    center). Tapping it plays a rotateY card-flip on the preview and rebinds
 *    the opposite lens.
 *
 * 2. Bind-failure fallback: camera-scan's startCamera() swallows bind
 *    exceptions, so a failed bind (observed on some tablets/pads) otherwise
 *    leaves a silent black screen.
 *
 * 3. Screen flash ([FillLightPlan]): on cameras without a flash unit (front)
 *    the flashlight button lights two white bars (top/bottom) at full window
 *    brightness instead of the torch.
 *
 * 4. Tablet (sw600dp) adaptation:
 *    - Orientation is set to FULL_SENSOR *before* framework Activity.onCreate
 *      via addOnContextAvailableListener, bypassing the large-screen compat
 *      policy that ignores runtime orientation changes from manifest-portrait apps.
 *    - Tablet scanner layouts (`zxl_camera_scan_tablet` / `activity_qrcode_scan` in
 *      `layout-w600dp`) host preview + viewfinder + HUD inside a centered, rounded
 *      `tabletScanViewport`. Viewfinder frame, tip label, torch button and switch
 *      button are positioned by [TabletScanLayoutPlan] so they never overlap and
 *      never collide with the top bar or navigation bar in portrait or landscape.
 *    - Phones keep fullscreen preview, unchanged layout, and portrait lock.
 *    - Rotation on a tablet rebinds camera use cases with the current display
 *      `targetRotation` so CameraX Preview & ImageAnalysis never go sideways.
 */
abstract class BarcodeCameraScanActivity : BaseCameraScanActivity<Result>() {

    protected var viewfinderView: ViewfinderView? = null
    private var swipeBackController: EdgeSwipeBackController? = null

    private var ivSwitchCamera: View? = null

    /** 前置补光区域（上下两条白色）；布局中可缺省。 */
    private var screenFlashTop: View? = null
    private var screenFlashBottom: View? = null

    /** 屏幕补光是否点亮（无闪光灯摄像头时手电筒按钮的替代行为）。 */
    private var isScreenFlashOn = false

    /** 点亮补光前的窗口亮度，用于恢复；-1 表示系统跟随（BRIGHTNESS_OVERRIDE_NONE）。 */
    private var savedScreenBrightness: Float? = null

    /** Lens facing the user prefers (default back); toggled by the switch button. */
    @CameraSelector.LensFacing
    private var preferredLensFacing = CameraSelector.LENS_FACING_BACK

    /** Lens facing used by the most recently applied camera config. */
    @CameraSelector.LensFacing
    private var currentLensFacing = CameraSelector.LENS_FACING_BACK

    /** Current position in the bind-failure fallback chain, see [CameraFacingPlan]. */
    private var cameraStartAttempt = 0

    private val mainHandler = Handler(Looper.getMainLooper())

    private val bindWatchdog = Runnable { onBindWatchdog() }

    /** True while a card-flip is in progress; extra taps are ignored. */
    private var isFlipping = false

    /** 0→90° half of the flip has finished; we are waiting to reveal. */
    private var flipFirstHalfDone = false

    /** Wall-clock of the current flip, used by [CameraSwitchTiming.shouldReveal]. */
    private var flipStartedAtElapsed = 0L

    /** Generation so a late stream observer from a previous flip cannot reveal this one. */
    private var flipGeneration = 0

    private var flipSawStreamGap = false

    private var previewStreamObserver: Observer<PreviewView.StreamState>? = null

    // ---- Tablet scanner viewport & rotation state ----
    private var tabletScanViewport: View? = null
    private var tvScanTip: TextView? = null
    private var tabletHudConfigured = false

    /** Last display rotation applied to camera config; -1 = not yet bound. */
    private var appliedDisplayRotation = -1

    /** Last window dimensions (px) used to size the tablet viewport. */
    private var lastMeasuredScreenHeightPx = 0

    private val relayoutRunnable = Runnable {
        applyTabletViewportLayout(force = false)
        updateHudPositions()
    }

    private val flipPoll = object : Runnable {
        override fun run() {
            if (!isFlipping) return
            maybeRevealFlip()
            if (isFlipping) {
                mainHandler.postDelayed(this, CameraSwitchTiming.POLL_MS)
            }
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        // 在 framework Activity.onCreate 之前设置方向：绕过 Manifest portrait 在大屏兼容模式下
        // 被忽略 requestedOrientation 并强制套竖屏黑边的问题。
        installEarlyTabletOrientation()
        super.onCreate(savedInstanceState)
        applyTabletOrientationIfNeeded()
    }

    /**
     * 注册 OnContextAvailableListener：在 framework Activity.onCreate 设置 Window/方向之前执行。
     * 提取为 open 便于覆写测试或宿主扩展；平板设 FULL_SENSOR，手机显式锁 PORTRAIT。
     */
    protected open fun installEarlyTabletOrientation() {
        addOnContextAvailableListener {
            applyTabletOrientationIfNeeded()
        }
    }

    private fun isTabletDevice(): Boolean {
        return resources.getBoolean(R.bool.zxl_is_tablet)
    }

    private fun applyTabletOrientationIfNeeded() {
        if (isTabletDevice()) {
            runCatching {
                if (requestedOrientation != ActivityInfo.SCREEN_ORIENTATION_FULL_SENSOR) {
                    requestedOrientation = ActivityInfo.SCREEN_ORIENTATION_FULL_SENSOR
                }
            }
        }
    }

    /** 平板下是否使用带 tabletScanViewport 的布局（由 layout-w600dp 限定符自动命中）。 */
    protected open fun hasTabletScanViewport(): Boolean {
        return tabletScanViewport != null
    }

    /** 子类使用 POPULAR 宽取景框时覆写为 true（默认 false 经典方框）。 */
    protected open fun isPopularTabletViewfinder(): Boolean = false

    override fun getLayoutId(): Int {
        // Android 资源系统按窗口宽度限定符自动选择：
        //   layout/zxl_camera_scan.xml         (w < 600dp，手机/窄分屏)
        //   layout-w600dp/zxl_camera_scan.xml  (w >= 600dp，平板)
        return R.layout.zxl_camera_scan
    }

    override fun initUI() {
        val viewfinderViewId = getViewfinderViewId()
        if (viewfinderViewId != View.NO_ID && viewfinderViewId != 0) {
            viewfinderView = findViewById(viewfinderViewId)
        }
        super.initUI()
        val switchCameraId = getSwitchCameraViewId()
        if (switchCameraId != View.NO_ID && switchCameraId != 0) {
            ivSwitchCamera = findViewById(switchCameraId)
            ivSwitchCamera?.setOnClickListener { switchCameraFacing() }
        }
        screenFlashTop = findViewById(R.id.screenFlashTop)
        screenFlashBottom = findViewById(R.id.screenFlashBottom)
        tabletScanViewport = findViewById(R.id.tabletScanViewport)
        tvScanTip = findViewById(R.id.tvScanTip)

        findViewById<View>(R.id.ivScanBack)?.setOnClickListener {
            onTabletToolbarBack()
        }
        findViewById<TextView>(R.id.tvScanTitle)?.let { titleView ->
            val appLabel = applicationInfo.loadLabel(packageManager)?.toString().orEmpty()
            if (appLabel.isNotBlank()) {
                titleView.text = appLabel
            }
        }

        configureTabletViewfinder()
        setupTabletInsetsAndLayoutListener()
        sizeScreenFlashViews()
        swipeBackController = EdgeSwipeBackController.install(this)
    }

    /** 平板顶栏返回按钮行为；默认 finish()，子类可覆写为自定义返回动画。 */
    protected open fun onTabletToolbarBack() {
        onBackPressedDispatcher.onBackPressed()
    }

    private fun configureTabletViewfinder() {
        val vf = viewfinderView ?: return
        if (tabletScanViewport == null) return
        // 平板取景框改用居中 TextView 显示提示文字，避免 ViewfinderView StaticLayout 偏右。
        vf.setLabelText("")
        // ViewfinderView.FrameGravity.TOP 对应 mValue = 2。
        val topGravity = ViewfinderView.FrameGravity.values().firstOrNull {
            it.name == "TOP"
        } ?: return
        vf.setFrameGravity(topGravity)
    }

    private fun setupTabletInsetsAndLayoutListener() {
        val viewport = tabletScanViewport ?: return
        // 记录系统栏 insets；具体布局由 applyTabletViewportLayout 按父容器尺寸统一计算。
        var insetL = 0
        var insetT = 0
        var insetR = 0
        var insetB = 0
        ViewCompat.setOnApplyWindowInsetsListener(viewport) { _, insets ->
            val sysBars = insets.getInsets(
                WindowInsetsCompat.Type.systemBars() or WindowInsetsCompat.Type.displayCutout()
            )
            insetL = sysBars.left
            insetT = sysBars.top
            insetR = sysBars.right
            insetB = sysBars.bottom
            applyTabletViewportLayout(
                force = false,
                insetLeft = insetL,
                insetTop = insetT,
                insetRight = insetR,
                insetBottom = insetB
            )
            insets
        }
        viewport.addOnLayoutChangeListener { _, _, _, _, _, _, _, _, _ ->
            applyTabletViewportLayout(
                force = false,
                insetLeft = insetL,
                insetTop = insetT,
                insetRight = insetR,
                insetBottom = insetB
            )
            updateHudPositions()
        }
        mainHandler.post { applyTabletViewportLayout(force = true) }
    }

    private fun applyTabletViewportLayout(
        force: Boolean,
        insetLeft: Int = 0,
        insetTop: Int = 0,
        insetRight: Int = 0,
        insetBottom: Int = 0
    ) {
        val viewport = tabletScanViewport ?: return
        val parent = viewport.parent as? View ?: return
        val rootW = if (parent.width > 0) parent.width else resources.displayMetrics.widthPixels
        val rootH = if (parent.height > 0) parent.height else resources.displayMetrics.heightPixels
        val density = resources.displayMetrics.density
        val densityDp = resources.configuration.densityDpi / 160f

        val availW = (rootW - insetLeft - insetRight).coerceAtLeast(1)
        val availH = (rootH - insetTop - insetBottom).coerceAtLeast(1)

        val bounded = TabletScanLayoutPlan.useBoundedViewport(
            isTablet = isTabletDevice(),
            windowWidthDp = (availW / densityDp).roundToInt(),
            windowHeightDp = (availH / densityDp).roundToInt()
        )

        val rect = TabletScanLayoutPlan.computeViewport(availW, availH, density, bounded)
        val finalLeft = insetLeft + rect.left
        val finalTop = insetTop + rect.top

        val params = viewport.layoutParams as? FrameLayout.LayoutParams ?: return
        val changed = force ||
            params.width != rect.width ||
            params.height != rect.height ||
            params.leftMargin != finalLeft ||
            params.topMargin != finalTop

        if (changed) {
            params.width = rect.width
            params.height = rect.height
            params.leftMargin = finalLeft
            params.topMargin = finalTop
            params.gravity = android.view.Gravity.TOP or android.view.Gravity.START
            viewport.layoutParams = params
        }

        // 大屏圆角卡片视口，小窗口（接近铺满）用直角。
        val radiusDp = if (bounded) {
            TabletScanLayoutPlan.VIEWPORT_CORNER_RADIUS_DP
        } else {
            0f
        }
        viewport.outlineProvider = object : android.view.ViewOutlineProvider() {
            override fun getOutline(view: View, outline: android.graphics.Outline) {
                outline.setRoundRect(0, 0, view.width, view.height, radiusDp * density)
            }
        }
        viewport.clipToOutline = true
        viewport.invalidateOutline()

        if (changed || !tabletHudConfigured) {
            tabletHudConfigured = true
            updateHudPositions()
        }
    }

    /** 按 TabletScanLayoutPlan 计算取景框、提示、手电筒、切换镜头的位置并应用。 */
    private fun updateHudPositions() {
        val viewport = tabletScanViewport ?: return
        val vpW = viewport.width
        val vpH = viewport.height
        if (vpW <= 0 || vpH <= 0) return
        val density = resources.displayMetrics.density

        val tipView = tvScanTip
        val tipEnabled = tipView != null && !tipView.text.isNullOrBlank() &&
            tipView.visibility != View.GONE

        val geo = TabletScanLayoutPlan.computeScannerGeometry(
            viewportWidthPx = vpW,
            viewportHeightPx = vpH,
            density = density,
            hasTipLabel = tipEnabled,
            popularStyle = isPopularTabletViewfinder()
        )

        viewfinderView?.let { vf ->
            // 确保 frameWidth/frameHeight 显式等于计算值，旋转后 initFrame 不会沿用旧尺寸。
            vf.setFrameWidth(geo.frameWidthPx)
            vf.setFrameHeight(geo.frameHeightPx)
            vf.setLabelText("")
            // frameGravity = TOP 时 ViewfinderView 直接用 framePaddingTop 作为框顶绝对 Y。
            vf.setFramePaddingTop(geo.frameTopPx)
            vf.requestLayout()
            vf.invalidate()
        }

        tipView?.let { tv ->
            if (tv.text.isNullOrBlank()) {
                tv.visibility = View.GONE
            } else {
                tv.visibility = View.VISIBLE
                val fm = tv.paint.fontMetrics
                val halfTextHeight = ((fm.descent - fm.ascent) / 2f).roundToInt()
                val params = (tv.layoutParams as? FrameLayout.LayoutParams)?.apply {
                    gravity = android.view.Gravity.TOP or android.view.Gravity.CENTER_HORIZONTAL
                    topMargin = (geo.tipCenterYPx - halfTextHeight).roundToInt().coerceAtLeast(0)
                    bottomMargin = 0
                }
                if (params != null) {
                    tv.layoutParams = params
                }
            }
        }

        ivFlashlight?.let { torch ->
            val heightPx = torch.layoutParams.height.takeIf { it > 0 }
                ?: (TabletScanLayoutPlan.TORCH_BUTTON_SIZE_DP * density).roundToInt()
            val params = (torch.layoutParams as? FrameLayout.LayoutParams)?.apply {
                gravity = android.view.Gravity.TOP or android.view.Gravity.CENTER_HORIZONTAL
                topMargin = (geo.torchCenterYPx - heightPx / 2f).roundToInt().coerceAtLeast(0)
                bottomMargin = 0
            }
            if (params != null) torch.layoutParams = params
        }

        ivSwitchCamera?.let { sw ->
            val heightPx = sw.layoutParams.height.takeIf { it > 0 }
                ?: (TabletScanLayoutPlan.SWITCH_BUTTON_SIZE_DP * density).roundToInt()
            val params = (sw.layoutParams as? FrameLayout.LayoutParams)?.apply {
                gravity = android.view.Gravity.TOP or android.view.Gravity.CENTER_HORIZONTAL
                topMargin = (geo.switchCenterYPx - heightPx / 2f).roundToInt().coerceAtLeast(0)
                bottomMargin = 0
            }
            if (params != null) sw.layoutParams = params
        }
    }

    /** 补光区域高度：上 20% / 下 25% 当前窗口高，参考微信前置补光的占比。 */
    private fun sizeScreenFlashViews() {
        val height = tabletScanViewport?.parent?.let { (it as? View)?.height }?.takeIf { it > 0 }
            ?: resources.displayMetrics.heightPixels
        screenFlashTop?.layoutParams?.height = (height * SCREEN_FLASH_TOP_RATIO).toInt()
        screenFlashBottom?.layoutParams?.height = (height * SCREEN_FLASH_BOTTOM_RATIO).toInt()
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        mainHandler.removeCallbacks(relayoutRunnable)
        mainHandler.postDelayed(relayoutRunnable, 60L)
    }

    override fun onResume() {
        super.onResume()
        if (isTabletDevice()) {
            syncCameraRotationIfNeeded()
            applyTabletViewportLayout(force = false)
        }
    }

    /**
     * 当平板显示方向发生 90° 档位变化时，重新绑定当前镜头的 CameraX use cases，
     * 使 Preview targetRotation 与 ImageAnalysis targetRotation 和显示方向一致。
     */
    private fun syncCameraRotationIfNeeded() {
        if (!isTabletDevice()) return
        if (ContextCompat.checkSelfPermission(this, Manifest.permission.CAMERA) !=
            PackageManager.PERMISSION_GRANTED
        ) return
        val currentRotation = display?.rotation ?: android.view.Surface.ROTATION_0
        if (appliedDisplayRotation == currentRotation) return
        appliedDisplayRotation = currentRotation
        if (cameraScan?.camera != null && !isFinishing && !isDestroyed) {
            applyCameraConfigForAttempt()
            cameraScan?.startCamera()
            scheduleBindWatchdog()
        }
    }

    override fun initCameraScan(cameraScan: CameraScan<Result>) {
        super.initCameraScan(cameraScan)
        cameraScan.setNeedTouchZoom(true)
        cameraScan.bindFlashlightView(null)
        ivFlashlight?.visibility = View.VISIBLE
        applyCameraConfigForAttempt()
        probeCameraAvailability()
    }

    override fun startCamera() {
        super.startCamera()
        if (isTabletDevice()) {
            appliedDisplayRotation = display?.rotation ?: android.view.Surface.ROTATION_0
        }
        scheduleBindWatchdog()
    }

    override fun requestCameraPermissionResult(granted: Boolean) {
        super.requestCameraPermissionResult(granted)
        if (granted) {
            applyCameraConfigForAttempt()
            scheduleBindWatchdog()
        }
    }

    override fun onDestroy() {
        mainHandler.removeCallbacks(bindWatchdog)
        mainHandler.removeCallbacks(flipPoll)
        mainHandler.removeCallbacks(relayoutRunnable)
        detachPreviewStreamObserver()
        if (isScreenFlashOn) {
            setScreenFlash(false) // 恢复窗口亮度，避免带出到其它页面
        }
        super.onDestroy()
    }

    override fun createAnalyzer(): Analyzer<Result>? {
        return MultiFormatAnalyzer()
    }

    @IdRes
    open fun getViewfinderViewId(): Int {
        return R.id.viewfinderView
    }

    @IdRes
    open fun getSwitchCameraViewId(): Int {
        return R.id.ivSwitchCamera
    }

    override fun onClickFlashlight() {
        val hasFlashUnit = cameraScan?.camera?.cameraInfo?.hasFlashUnit()
        if (FillLightPlan.useScreenFlash(currentLensFacing, hasFlashUnit)) {
            setScreenFlash(!isScreenFlashOn)
        } else {
            super.onClickFlashlight()
        }
    }

    private fun setScreenFlash(on: Boolean) {
        if (on == isScreenFlashOn) return
        isScreenFlashOn = on
        if (on) {
            sizeScreenFlashViews()
        }
        screenFlashTop?.visibility = if (on) View.VISIBLE else View.GONE
        screenFlashBottom?.visibility = if (on) View.VISIBLE else View.GONE
        ivFlashlight?.isSelected = on
        val attrs = window.attributes
        if (on) {
            if (savedScreenBrightness == null) savedScreenBrightness = attrs.screenBrightness
            attrs.screenBrightness = 1.0f
        } else {
            attrs.screenBrightness =
                savedScreenBrightness ?: android.view.WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE
            savedScreenBrightness = null
        }
        window.attributes = attrs
    }

    protected fun switchCameraFacing() {
        if (isFlipping) return
        setScreenFlash(false)
        ivFlashlight?.isSelected = false

        preferredLensFacing = CameraFacingPlan.opposite(currentLensFacing)
        cameraStartAttempt = 0
        applyCameraConfigForAttempt()

        val preview = previewView
        if (preview == null || preview.width == 0) {
            cameraScan?.startCamera()
            scheduleBindWatchdog()
            return
        }

        beginFlip(preview)
        cameraScan?.startCamera()
        scheduleBindWatchdog()
    }

    private fun beginFlip(preview: PreviewView) {
        isFlipping = true
        flipFirstHalfDone = false
        flipStartedAtElapsed = SystemClock.elapsedRealtime()
        flipSawStreamGap = preview.previewStreamState.value != PreviewView.StreamState.STREAMING
        val generation = ++flipGeneration
        ivSwitchCamera?.isEnabled = false

        preview.animate().cancel()
        preview.cameraDistance = preview.width * CameraSwitchTiming.FLIP_PERSPECTIVE_RATIO
        preview.animate()
            .rotationY(90f)
            .setDuration(CameraSwitchTiming.FLIP_HALF_DURATION_MS)
            .setInterpolator(AccelerateInterpolator(CameraSwitchTiming.FLIP_INTERPOLATOR_FACTOR))
            .withEndAction {
                if (generation != flipGeneration || isFinishing || isDestroyed) return@withEndAction
                preview.rotationY = -90f
                flipFirstHalfDone = true
                maybeRevealFlip()
            }
            .start()

        attachPreviewStreamObserver(preview, generation)
        mainHandler.removeCallbacks(flipPoll)
        mainHandler.postDelayed(flipPoll, CameraSwitchTiming.POLL_MS)
    }

    private fun attachPreviewStreamObserver(preview: PreviewView, generation: Int) {
        detachPreviewStreamObserver()
        val liveData = preview.previewStreamState
        val observer = Observer<PreviewView.StreamState> { state ->
            if (generation != flipGeneration) return@Observer
            if (state != PreviewView.StreamState.STREAMING) {
                flipSawStreamGap = true
            } else if (flipSawStreamGap) {
                maybeRevealFlip()
            }
        }
        previewStreamObserver = observer
        liveData.observe(this, observer)
    }

    private fun detachPreviewStreamObserver() {
        val observer = previewStreamObserver ?: return
        previewView?.previewStreamState?.removeObserver(observer)
        previewStreamObserver = null
    }

    private fun isNewPreviewReady(): Boolean {
        return CameraSwitchTiming.isNewPreviewReady(
            cameraBound = cameraScan?.camera != null,
            sawStreamGap = flipSawStreamGap,
            streaming = previewView?.previewStreamState?.value == PreviewView.StreamState.STREAMING
        )
    }

    private fun maybeRevealFlip() {
        if (!isFlipping) return
        val elapsed = SystemClock.elapsedRealtime() - flipStartedAtElapsed
        if (!CameraSwitchTiming.shouldReveal(flipFirstHalfDone, isNewPreviewReady(), elapsed)) {
            return
        }
        revealFlip()
    }

    private fun revealFlip() {
        if (!isFlipping) return
        isFlipping = false
        mainHandler.removeCallbacks(flipPoll)
        detachPreviewStreamObserver()
        ivSwitchCamera?.isEnabled = true

        val preview = previewView ?: return
        preview.animate().cancel()
        if (preview.rotationY == 0f) return
        preview.animate()
            .rotationY(0f)
            .setDuration(CameraSwitchTiming.FLIP_HALF_DURATION_MS)
            .setInterpolator(DecelerateInterpolator(CameraSwitchTiming.FLIP_INTERPOLATOR_FACTOR))
            .start()
    }

    private fun applyCameraConfigForAttempt() {
        val step = CameraFacingPlan.step(preferredLensFacing, cameraStartAttempt)
        currentLensFacing = step.lensFacing
        val baseConfig = if (step.useFullConfig) {
            LogicalMultiCameraConfig(this, step.lensFacing, true)
        } else {
            MinimalCameraConfig(step.lensFacing)
        }
        // 平板显式传入真实 display.rotation，防止 CameraScan 默认 ROTATION_0 导致横屏流方向错乱。
        val config = if (isTabletDevice()) {
            val rotation = display?.rotation ?: android.view.Surface.ROTATION_0
            appliedDisplayRotation = rotation
            TargetRotationCameraConfig(baseConfig, rotation)
        } else {
            baseConfig
        }
        cameraScan?.setCameraConfig(config)
    }

    private fun scheduleBindWatchdog() {
        mainHandler.removeCallbacks(bindWatchdog)
        mainHandler.postDelayed(bindWatchdog, BIND_WATCHDOG_MS)
    }

    private fun onBindWatchdog() {
        if (isFinishing || isDestroyed) return
        if (ContextCompat.checkSelfPermission(this, Manifest.permission.CAMERA) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            return
        }
        if (cameraScan?.camera != null) return
        val maxAttempts = CameraFacingPlan.attemptCount(preferredLensFacing)
        if (cameraStartAttempt + 1 >= maxAttempts) {
            Toast.makeText(this, R.string.zxl_camera_open_failed, Toast.LENGTH_LONG).show()
            return
        }
        cameraStartAttempt++
        applyCameraConfigForAttempt()
        cameraScan?.startCamera()
        scheduleBindWatchdog()
    }

    private fun probeCameraAvailability() {
        val future = ProcessCameraProvider.getInstance(this)
        future.addListener({
            if (isFinishing || isDestroyed) return@addListener
            var hasBack = true
            var hasFront = true
            try {
                val provider = future.get()
                hasBack = provider.hasCamera(CameraSelector.DEFAULT_BACK_CAMERA)
                hasFront = provider.hasCamera(CameraSelector.DEFAULT_FRONT_CAMERA)
            } catch (e: Exception) {
                // 探测失败时保持默认假设，交给绑定降级链处理。
            }
            ivSwitchCamera?.visibility = if (hasBack && hasFront) View.VISIBLE else View.GONE
            if (tabletScanViewport != null) {
                updateHudPositions()
            }
            if (!hasBack && hasFront &&
                preferredLensFacing == CameraSelector.LENS_FACING_BACK &&
                cameraScan?.camera == null
            ) {
                preferredLensFacing = CameraSelector.LENS_FACING_FRONT
                cameraStartAttempt = 0
                applyCameraConfigForAttempt()
                cameraScan?.startCamera()
                scheduleBindWatchdog()
            }
        }, ContextCompat.getMainExecutor(this))
    }

    private companion object {
        /** 相机绑定看门狗超时；绑定通常 1 秒内完成，3 秒容忍慢设备。 */
        const val BIND_WATCHDOG_MS = 3000L

        const val SCREEN_FLASH_TOP_RATIO = 0.20f
        const val SCREEN_FLASH_BOTTOM_RATIO = 0.25f
    }
}
