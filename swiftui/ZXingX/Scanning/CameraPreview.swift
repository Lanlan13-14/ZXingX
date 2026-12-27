//
//  CameraPreview.swift
//  ZXingX (iOS)
//
//  AVCaptureVideoPreviewLayer wrapped for SwiftUI (UIViewRepresentable bridge).
//
//  Apple iPhone Duo / orientation guidance compliance:
//  - Does NOT read `windowScene.interfaceOrientation` or `UIDevice.orientation`
//    to compute preview rotation or layout. Instead uses iOS 17+
//    `AVCaptureDevice.RotationCoordinator`, which computes
//    `videoRotationAngleForHorizonLevelPreview` relative to gravity and works
//    seamlessly across iPhone, iPad, and iPhone Duo's inner/outer displays
//    (where the display a camera faces can change on fold/unfold).
//  - Rebinds the rotation coordinator whenever the active capture device or
//    preview layer changes.

import AVFoundation
import Combine
import SwiftUI
import UIKit

struct CameraPreview: UIViewRepresentable {

    final class PreviewView: UIView {
        override class var layerClass: AnyClass {
            AVCaptureVideoPreviewLayer.self
        }

        var previewLayer: AVCaptureVideoPreviewLayer {
            // swiftlint:disable:next force_cast
            layer as! AVCaptureVideoPreviewLayer
        }

        private var rotationCoordinator: AVCaptureDevice.RotationCoordinator?
        private var rotationCancellable: AnyCancellable?

        var onRotationUpdated: (() -> Void)?

        override func layoutSubviews() {
            super.layoutSubviews()
            applyHorizonLevelRotation()
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            applyHorizonLevelRotation()
        }

        func bindRotation(device: AVCaptureDevice?) {
            guard let device else {
                rotationCancellable = nil
                rotationCoordinator = nil
                return
            }
            if rotationCoordinator?.device == device {
                applyHorizonLevelRotation()
                return
            }
            let coordinator = AVCaptureDevice.RotationCoordinator(
                device: device,
                previewLayer: previewLayer
            )
            rotationCoordinator = coordinator
            rotationCancellable = coordinator
                .publisher(for: \.videoRotationAngleForHorizonLevelPreview)
                .receive(on: DispatchQueue.main)
                .sink { [weak self] _ in
                    self?.applyHorizonLevelRotation()
                    self?.onRotationUpdated?()
                }
            applyHorizonLevelRotation()
        }

        private func applyHorizonLevelRotation() {
            guard let connection = previewLayer.connection else { return }
            let angle: CGFloat
            if let coordinator = rotationCoordinator {
                angle = coordinator.videoRotationAngleForHorizonLevelPreview
            } else {
                // Fallback only before device is attached: default portrait upright angle 90.
                angle = 90
            }
            if connection.isVideoRotationAngleSupported(angle), connection.videoRotationAngle != angle {
                connection.videoRotationAngle = angle
            }
        }
    }

    final class Coordinator {
        var onPinch: (CGFloat, UIGestureRecognizer.State) -> Void

        init(onPinch: @escaping (CGFloat, UIGestureRecognizer.State) -> Void) {
            self.onPinch = onPinch
        }

        @objc func pinched(_ gesture: UIPinchGestureRecognizer) {
            onPinch(gesture.scale, gesture.state)
        }
    }

    let session: AVCaptureSession
    var captureDevice: AVCaptureDevice? = nil
    let onAttachLayer: (AVCaptureVideoPreviewLayer) -> Void
    let onPinch: (CGFloat, UIGestureRecognizer.State) -> Void
    var onRotationUpdated: (() -> Void)? = nil
    var onHostViewReady: ((UIView) -> Void)? = nil

    func makeCoordinator() -> Coordinator {
        Coordinator(onPinch: onPinch)
    }

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.backgroundColor = .black
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill
        view.onRotationUpdated = onRotationUpdated

        let pinch = UIPinchGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.pinched(_:))
        )
        view.addGestureRecognizer(pinch)

        onAttachLayer(view.previewLayer)
        view.bindRotation(device: captureDevice)
        onHostViewReady?(view)
        return view
    }

    func updateUIView(_ uiView: PreviewView, context: Context) {
        if uiView.previewLayer.session !== session {
            uiView.previewLayer.session = session
        }
        uiView.onRotationUpdated = onRotationUpdated
        uiView.bindRotation(device: captureDevice)
        onHostViewReady?(uiView)
    }
}
