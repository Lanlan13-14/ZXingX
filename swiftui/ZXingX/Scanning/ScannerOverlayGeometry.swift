//
//  ScannerOverlayGeometry.swift
//  ZXingX (iOS) — size-class & container-bounds driven viewfinder geometry
//
//  Apple iPhone Duo guidance ("Designing for iPhone Duo" HIG):
//  - Do NOT decide layout from device idiom or orientation.
//    Use size classes, safe-area insets, and available container size.
//  - Keep controls clear of reserved regions (active front camera occlusions
//    and center folding division when partially folded).
//  - Avoid extreme layout jumps between poses.
//
//  All functions here are pure (CoreGraphics + SwiftUI enums only) so XCTest can
//  exercise iPhone outer-display, Duo inner-display, iPad, and Split View shapes
//  without a camera or UIKit window.
//

import CoreGraphics
import SwiftUI

struct ScannerOverlayGeometry: Equatable {

    let frame: CGRect
    let tipCenter: CGPoint?
    let torchCenter: CGPoint?
    let switchCenter: CGPoint?
    let backButtonCenter: CGPoint

    static let torchButtonDiameter: CGFloat = 52
    static let switchButtonDiameter: CGFloat = 52
    static let backButtonDiameter: CGFloat = 44
    static let topBarHeight: CGFloat = 56

    /// Pure geometry computation.
    ///
    /// - Parameters:
    ///   - size: available container bounds (width, height in points).
    ///   - horizontalSizeClass: environment size class (nil allowed).
    ///   - safeArea: container safe-area insets (leading/trailing/top/bottom) measured
    ///     from UIKit `view.safeAreaInsets`, which accounts for vertical side bars
    ///     and Dynamic Island on iPhone Duo automatically.
    static func compute(
        isFullScreenMode: Bool,
        hasTipLabel: Bool,
        showsTorch: Bool,
        showsSwitchCamera: Bool,
        size: CGSize,
        horizontalSizeClass: UserInterfaceSizeClass?,
        safeArea: EdgeInsets = EdgeInsets(),
        occlusions: [CGRect] = [],
        foldDivisions: [CGRect] = []
    ) -> ScannerOverlayGeometry {
        guard size.width > 0, size.height > 0 else {
            return ScannerOverlayGeometry(
                frame: .zero,
                tipCenter: nil,
                torchCenter: nil,
                switchCenter: nil,
                backButtonCenter: .zero
            )
        }

        // Layout envelope depends on available container size + size class,
        // never on device idiom or orientation.
        let isWideEnvelope = DuoLayout.usesTwoColumnGrid(
            availableSize: size,
            horizontalSizeClass: horizontalSizeClass
        ) && size.width >= 700

        // Effective content envelope inside safe areas (respects vertical bars on either side).
        let envLeft = safeArea.leading
        let envRight = size.width - safeArea.trailing
        let envWidth = max(0, envRight - envLeft)
        let envCenterX = envLeft + envWidth / 2

        let backButton = CGPoint(
            x: safeArea.leading + 12 + backButtonDiameter / 2,
            y: safeArea.top + 10 + backButtonDiameter / 2
        )

        let switchCenter: CGPoint? = showsSwitchCamera
            ? CGPoint(
                x: envCenterX,
                y: size.height - safeArea.bottom - 28 - switchButtonDiameter / 2
            )
            : nil

        // Reserve space below top bar and above bottom switch control.
        let zoneTop = backButton.y + backButtonDiameter / 2 + 20
        let switchTopEdge = switchCenter.map { $0.y - switchButtonDiameter / 2 }
            ?? (size.height - safeArea.bottom - 20)
        let zoneBottom = switchTopEdge - 16
        let zoneHeight = max(100, zoneBottom - zoneTop)

        let tipBelow: CGFloat = (!isFullScreenMode && hasTipLabel) ? (28 + 11 + 14) : 14
        let torchSize = torchButtonDiameter
        let reservedBelow = tipBelow + torchSize + 8
        let availableForFrame = max(80, zoneHeight - reservedBelow)

        // Short landscape envelope (e.g. iPhone Duo outer display in landscape, height ~400):
        // place torch to the side of the frame instead of stacking into the switch button.
        let sidePlacement = zoneHeight < 360

        let frame: CGRect
        if isFullScreenMode {
            let maxWidth = isWideEnvelope ? min(envWidth * 0.64, 720) : min(envWidth * 0.86, 420)
            let effectiveAff = sidePlacement ? max(90, zoneHeight - 24) : availableForFrame
            let width = max(80, min(maxWidth, effectiveAff * (sidePlacement ? 1.1 : 1.33)))
            let height = min(width * 0.68, effectiveAff)
            let blockH = height + (sidePlacement ? 8 : reservedBelow)
            let top = zoneTop + max(0, (zoneHeight - blockH) / 2)
            frame = CGRect(x: envCenterX - width / 2, y: top, width: width, height: height)
        } else {
            let widthFactor: CGFloat = isWideEnvelope ? 0.46 : 0.625
            let capWidth: CGFloat = isWideEnvelope ? 360 : envWidth * 0.625
            let rawSide = min(envWidth * widthFactor, capWidth, 360)
            let effectiveAff = sidePlacement ? max(90, zoneHeight - 16) : availableForFrame
            let side = max(80, min(rawSide, effectiveAff))
            let blockH = side + (sidePlacement ? 8 : reservedBelow)
            let top = zoneTop + max(0, (zoneHeight - blockH) / 2)
            frame = CGRect(x: envCenterX - side / 2, y: top, width: side, height: side)
        }

        let rawTip: CGPoint? = (!isFullScreenMode && hasTipLabel && !sidePlacement)
            ? CGPoint(x: envCenterX, y: frame.maxY + 28)
            : nil
        let tipCenter: CGPoint? = rawTip.map {
            DuoLayout.adjustedCenterForFold(
                proposedCenter: $0,
                elementHalfWidth: 80,
                containerWidth: envWidth,
                containerMinX: envLeft,
                foldRects: foldDivisions
            )
        }

        let rawTorch: CGPoint = sidePlacement
            ? CGPoint(x: min(envRight - torchSize / 2 - 12, frame.maxX + torchSize / 2 + 28), y: frame.midY)
            : CGPoint(x: envCenterX, y: frame.maxY + tipBelow + torchSize / 2)
        let torchAvoidFold = DuoLayout.adjustedCenterForFold(
            proposedCenter: rawTorch,
            elementHalfWidth: torchSize / 2,
            containerWidth: envWidth,
            containerMinX: envLeft,
            foldRects: foldDivisions
        )
        let torchCenter: CGPoint? = showsTorch
            ? ReservedRegionSupport.centerAvoidingOcclusions(
                torchAvoidFold,
                buttonRadius: torchSize / 2,
                containerSize: size,
                occlusions: occlusions
            )
            : nil

        let safeSwitch: CGPoint? = switchCenter.map {
            DuoLayout.adjustedCenterForFold(
                proposedCenter: $0,
                elementHalfWidth: switchButtonDiameter / 2,
                containerWidth: envWidth,
                containerMinX: envLeft,
                foldRects: foldDivisions
            )
        }

        return ScannerOverlayGeometry(
            frame: frame,
            tipCenter: tipCenter,
            torchCenter: torchCenter,
            switchCenter: safeSwitch,
            backButtonCenter: backButton
        )
    }
}
