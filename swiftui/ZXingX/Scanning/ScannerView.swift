//
//  ScannerView.swift
//  ZXingX (iOS)
//
//  Full-screen scanner page. Follows Apple's iPhone Duo guidelines:
//  - Layout uses GeometryReader container size + horizontalSizeClass +
//    live UIKit safeAreaInsets (which track vertical side bars and camera
//    occlusions on Duo), never fixed screen sizes or interfaceOrientation.
//  - Uses AVCaptureDevice.RotationCoordinator via CameraPreview so preview
//    rotation stays gravity-level across displays and poses.
//  - Respects ReservedRegion divisions/occlusions on iOS 27.1+.

import AVFoundation
import SwiftUI
import UIKit

/// Tracks the real UIKit safe-area insets of the hosting window/view.
/// On iPhone Duo with vertical bars on one edge, UIKit reports that bar's width
/// in `safeAreaInsets.left` or `safeAreaInsets.right` (or `.top` for status bar).
private final class SafeAreaTrackingView: UIView {
    var onInsetsChanged: ((UIEdgeInsets) -> Void)?

    override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        onInsetsChanged?(safeAreaInsets)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        onInsetsChanged?(safeAreaInsets)
    }
}

private struct SafeAreaProbe: UIViewRepresentable {
    let onChange: (EdgeInsets) -> Void

    func makeUIView(context: Context) -> SafeAreaTrackingView {
        let v = SafeAreaTrackingView()
        v.isUserInteractionEnabled = false
        v.backgroundColor = .clear
        v.onInsetsChanged = { insets in
            let converted = EdgeInsets(
                top: insets.top,
                leading: insets.left,
                bottom: insets.bottom,
                trailing: insets.right
            )
            onChange(converted)
        }
        return v
    }

    func updateUIView(_ uiView: SafeAreaTrackingView, context: Context) {
        uiView.onInsetsChanged = { insets in
            onChange(EdgeInsets(top: insets.top, leading: insets.left, bottom: insets.bottom, trailing: insets.right))
        }
    }
}

struct ScannerView: View {

    let mode: ScanMode

    @EnvironmentObject private var router: Router
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @StateObject private var controller: CameraController

    @State private var measuredSafeArea = EdgeInsets()
    @State private var flipAngle = 0.0
    @State private var isFlipping = false
    @State private var flipFirstHalfDone = false
    @State private var flipStartedAt: Date?
    @State private var flipEpochAtStart = 0
    @State private var flipPollTask: Task<Void, Never>?
    @State private var flipGeneration = 0

    init(mode: ScanMode) {
        self.mode = mode
        _controller = StateObject(wrappedValue: CameraController(mode: mode))
    }

    var body: some View {
        ToolbarVerticalEdgeReader { verticalBarEdge in
            GeometryReader { proxy in
                let reserved = ReservedRegionSupport.snapshot(from: proxy)
                let effectiveSafeArea = mergedSafeArea(
                    proxyInsets: proxy.safeAreaInsets,
                    measured: measuredSafeArea
                )
                let geo = ScannerOverlayGeometry.compute(
                    isFullScreenMode: mode == .qrFullScreen,
                    hasTipLabel: mode == .qrBox,
                    showsTorch: controller.isTorchAvailable || controller.isFrontCamera,
                    showsSwitchCamera: controller.canSwitchCamera,
                    size: proxy.size,
                    horizontalSizeClass: horizontalSizeClass,
                    safeArea: effectiveSafeArea,
                    occlusions: reserved.occlusions,
                    foldDivisions: reserved.divisions
                )

                ZStack {
                    Color.black

                    // Safe area probe sits in an invisible point so it reports window insets.
                    SafeAreaProbe { insets in
                        if insets != measuredSafeArea {
                            measuredSafeArea = insets
                        }
                    }
                    .frame(width: 1, height: 1)
                    .opacity(0.01)
                    .allowsHitTesting(false)

                    CameraPreview(
                        session: controller.session,
                        captureDevice: controller.activeCaptureDevice,
                        onAttachLayer: { layer in controller.attachPreviewLayer(layer) },
                        onPinch: { scale, state in controller.handlePinch(scale: scale, phase: state) },
                        onRotationUpdated: {
                            controller.handlePreviewRotationUpdated()
                            controller.updateAnalysisRect(
                                previewBounds: CGRect(origin: .zero, size: proxy.size)
                            )
                        },
                        onHostViewReady: { hostView in
                            controller.attachHostView(hostView)
                        }
                    )
                    .rotation3DEffect(
                        .degrees(flipAngle),
                        axis: (x: 0, y: 1, z: 0),
                        anchor: .center,
                        perspective: 0.4
                    )

                    if controller.isScreenFlashOn {
                        VStack(spacing: 0) {
                            Rectangle()
                                .fill(.white)
                                .frame(height: proxy.size.height * 0.20)
                            Spacer()
                            Rectangle()
                                .fill(.white)
                                .frame(height: proxy.size.height * 0.25)
                        }
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                        .transition(.opacity)
                    }

                    ViewfinderOverlay(
                        mode: mode,
                        previewSize: proxy.size,
                        horizontalSizeClass: horizontalSizeClass,
                        safeArea: effectiveSafeArea,
                        occlusions: reserved.occlusions,
                        foldDivisions: reserved.divisions,
                        resultPoint: controller.resultPoint,
                        torchOn: controller.isTorchOn || controller.isScreenFlashOn,
                        fillLightAvailable: controller.isTorchAvailable || controller.isFrontCamera,
                        showsSwitchCameraButton: controller.canSwitchCamera,
                        onToggleTorch: {
                            let on = controller.isTorchOn || controller.isScreenFlashOn
                            controller.setTorch(!on)
                        }
                    )

                    if controller.canSwitchCamera, let center = geo.switchCenter {
                        Button {
                            flipCamera()
                        } label: {
                            SwitchCameraIcon()
                                .frame(width: 26, height: 26)
                                .frame(width: 52, height: 52)
                                .background(.black.opacity(0.35), in: Circle())
                                .contentShape(Circle())
                        }
                        .disabled(isFlipping)
                        .accessibilityLabel("切换前置/后置摄像头")
                        .position(x: center.x, y: center.y)
                    }

                    backControl(verticalBarEdge: verticalBarEdge, safeArea: effectiveSafeArea, containerWidth: proxy.size.width)

                    if controller.state == .unauthorized {
                        permissionCard
                    }
                }
                .animation(.easeInOut(duration: 0.2), value: controller.isScreenFlashOn)
                .onChange(of: proxy.size) { newSize in
                    controller.handlePreviewRotationUpdated()
                    controller.updateAnalysisRect(
                        previewBounds: CGRect(origin: .zero, size: newSize)
                    )
                }
                .onAppear {
                    controller.updateAnalysisRect(
                        previewBounds: CGRect(origin: .zero, size: proxy.size)
                    )
                }
            }
        }
        .ignoresSafeArea()
        .toolbar(.hidden, for: .navigationBar)
        .onAppear {
            controller.onCodeScanned = { text, _ in handleDetected(text) }
            controller.resumeAnalysis()
            controller.start()
        }
        .onDisappear {
            flipPollTask?.cancel()
            flipPollTask = nil
            isFlipping = false
            controller.stop()
        }
        .onChange(of: scenePhase) { phase in
            if phase == .active {
                controller.resumeAnalysis()
            }
        }
        .onChange(of: controller.sessionEpoch) { _ in
            maybeRevealFlip(generation: flipGeneration)
        }
    }

    // MARK: - Safe area helpers

    private func mergedSafeArea(proxyInsets: EdgeInsets, measured: EdgeInsets) -> EdgeInsets {
        EdgeInsets(
            top: max(proxyInsets.top, measured.top),
            leading: max(proxyInsets.leading, measured.leading),
            bottom: max(proxyInsets.bottom, measured.bottom),
            trailing: max(proxyInsets.trailing, measured.trailing)
        )
    }

    /// Back button placement:
    /// - When the system presents vertical controls on a side (iPhone Duo vertical
    ///   bar mode), follow that edge so navigation stays consistent with the
    ///   Dynamic Island / status bar side (per HIG: top of vertical axis = primary
    ///   navigation). Our custom overlay hides the system navigation bar, so we
    ///   place our own back button along that same edge.
    /// - Otherwise place it in the top-left inside safe areas.
    private func backControl(verticalBarEdge: HorizontalEdge?, safeArea: EdgeInsets, containerWidth: CGFloat) -> some View {
        let button = Button {
            router.pop()
        } label: {
            Image(systemName: "chevron.left")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .background(.black.opacity(0.35), in: Circle())
                .contentShape(Circle())
        }
        .accessibilityLabel("返回")

        let position: CGPoint
        switch verticalBarEdge {
        case .leading:
            position = CGPoint(x: max(22, safeArea.leading / 2), y: safeArea.top + 64)
        case .trailing:
            position = CGPoint(x: containerWidth - max(22, safeArea.trailing / 2), y: safeArea.top + 64)
        default:
            position = CGPoint(x: safeArea.leading + 12 + 22, y: safeArea.top + 10 + 22)
        }
        return button.position(x: position.x, y: position.y)
    }

    // MARK: - Camera switching (card flip)

    private func flipCamera() {
        guard !isFlipping else { return }
        isFlipping = true
        flipFirstHalfDone = false
        flipStartedAt = Date()
        flipEpochAtStart = controller.sessionEpoch
        flipGeneration += 1
        let generation = flipGeneration

        controller.switchCamera()

        withAnimation(.easeIn(duration: Double(CameraController.flipHalfDurationMs) / 1000.0),
                      completionCriteria: .logicallyComplete) {
            flipAngle = 90
        } completion: {
            guard generation == flipGeneration else { return }
            flipAngle = -90
            flipFirstHalfDone = true
            maybeRevealFlip(generation: generation)
        }

        flipPollTask?.cancel()
        flipPollTask = Task { @MainActor in
            let interval = UInt64(CameraController.revealPollMs) * 1_000_000
            while !Task.isCancelled, generation == flipGeneration, isFlipping {
                try? await Task.sleep(nanoseconds: interval)
                guard !Task.isCancelled, generation == flipGeneration else { return }
                maybeRevealFlip(generation: generation)
            }
        }
    }

    private func maybeRevealFlip(generation: Int) {
        guard generation == flipGeneration, isFlipping else { return }
        let elapsedMs: Int
        if let start = flipStartedAt {
            elapsedMs = Int(Date().timeIntervalSince(start) * 1000)
        } else {
            elapsedMs = 0
        }
        let previewReady = controller.sessionEpoch != flipEpochAtStart
        if CameraController.shouldReveal(
            firstHalfDone: flipFirstHalfDone,
            previewReady: previewReady,
            elapsedMs: elapsedMs
        ) {
            revealFlip(generation: generation)
        }
    }

    private func revealFlip(generation: Int) {
        guard generation == flipGeneration, isFlipping else { return }
        isFlipping = false
        flipPollTask?.cancel()
        flipPollTask = nil
        withAnimation(.easeOut(duration: Double(CameraController.flipHalfDurationMs) / 1000.0)) {
            flipAngle = 0
        }
    }

    // MARK: - Result routing

    private func handleDetected(_ text: String) {
        if PaymentQrRouter.openIfPaymentQr(text) {
            if !mode.isContinuous {
                router.pop()
            }
            return
        }
        switch mode {
        case .continuous:
            router.open(.result(text))
        case .qrBox:
            router.replaceTopWith(.result(text))
        case .qrFullScreen:
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                router.replaceTopWith(.result(text))
            }
        }
    }

    private var permissionCard: some View {
        VStack(spacing: 16) {
            Image(systemName: "camera.fill")
                .font(.system(size: 40))
                .foregroundStyle(.white)
            Text("需要相机权限才能扫码")
                .font(.headline)
                .foregroundStyle(.white)
            Button("去设置开启") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(32)
        .background(.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 16))
    }
}
