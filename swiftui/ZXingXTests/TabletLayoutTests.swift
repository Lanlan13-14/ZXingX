//
//  TabletLayoutTests.swift
//  ZXingX (iOS) — unit tests for size-class-driven overlay geometry, Duo rules,
//  and reserved-region avoidance (pure logic, runs on any simulator).
//

import CoreGraphics
import SwiftUI
import XCTest
@testable import ZXingX

final class TabletLayoutTests: XCTestCase {

    // MARK: - Overlay geometry across Duo / iPad / iPhone envelopes

    func testOverlayPositionsAreNonOverlappingAcrossAllEnvelopes() {
        let envelopes: [(String, CGSize, UserInterfaceSizeClass?)] = [
            ("Duo outer portrait (5.4in)", CGSize(width: 393, height: 852), .compact),
            ("Duo outer landscape", CGSize(width: 780, height: 400), .compact),
            ("Duo inner portrait (7.6in)", CGSize(width: 840, height: 1040), .regular),
            ("Duo inner landscape", CGSize(width: 1100, height: 780), .regular),
            ("Duo folded half-portrait", CGSize(width: 420, height: 980), .compact),
            ("iPad portrait", CGSize(width: 820, height: 1180), .regular),
            ("iPad landscape", CGSize(width: 1180, height: 820), .regular),
            ("Split View narrow", CGSize(width: 400, height: 1000), .compact)
        ]
        for (name, size, hSizeClass) in envelopes {
            for isFullScreen in [false, true] {
                let safe = EdgeInsets(top: 28, leading: 68, bottom: 20, trailing: 12) // asymmetric side-bar case
                let geo = ScannerOverlayGeometry.compute(
                    isFullScreenMode: isFullScreen,
                    hasTipLabel: !isFullScreen,
                    showsTorch: true,
                    showsSwitchCamera: true,
                    size: size,
                    horizontalSizeClass: hSizeClass,
                    safeArea: safe
                )
                // Frame must lie inside the safe horizontal envelope (avoiding side vertical bars).
                let envMinX = safe.leading
                let envMaxX = size.width - safe.trailing
                XCTAssertGreaterThanOrEqual(geo.frame.minX, envMinX - 1, "\(name): frame left overlaps leading side bar")
                XCTAssertLessThanOrEqual(geo.frame.maxX, envMaxX + 1, "\(name): frame right overlaps trailing side bar")

                // Torch never collides with frame or switch button.
                if let torch = geo.torchCenter {
                    // If vertically below frame:
                    if torch.y > geo.frame.maxY {
                        XCTAssertGreaterThanOrEqual(
                            torch.y - ScannerOverlayGeometry.torchButtonDiameter / 2,
                            geo.frame.maxY - 0.5,
                            "\(name): torch overlaps frame"
                        )
                    } else {
                        // Horizontally beside frame:
                        XCTAssertGreaterThanOrEqual(torch.x - ScannerOverlayGeometry.torchButtonDiameter / 2, geo.frame.maxX, "\(name): side torch overlaps frame")
                        XCTAssertLessThanOrEqual(torch.x + ScannerOverlayGeometry.torchButtonDiameter / 2, envMaxX + 1, "\(name): side torch leaves safe area")
                    }
                    if let sw = geo.switchCenter {
                        // Horizontally side-by-side in tiny landscape windows (both centered on X=centerX vs torch to side):
                        if abs(torch.x - sw.x) < (ScannerOverlayGeometry.torchButtonDiameter / 2 + ScannerOverlayGeometry.switchButtonDiameter / 2) {
                            let torchBottom = torch.y + ScannerOverlayGeometry.torchButtonDiameter / 2
                            let switchTop = sw.y - ScannerOverlayGeometry.switchButtonDiameter / 2
                            XCTAssertGreaterThanOrEqual(switchTop, torchBottom - 0.5, "\(name): switch overlaps torch")
                        }
                        XCTAssertLessThanOrEqual(sw.y + ScannerOverlayGeometry.switchButtonDiameter / 2, size.height)
                    }
                }
                if let tip = geo.tipCenter {
                    XCTAssertGreaterThanOrEqual(tip.y - 10, geo.frame.maxY - 0.5, "\(name): tip overlaps frame")
                    if let torch = geo.torchCenter, torch.y > geo.frame.maxY {
                        XCTAssertLessThanOrEqual(tip.y + 10, torch.y - ScannerOverlayGeometry.torchButtonDiameter / 2 + 0.5, "\(name): tip overlaps torch")
                    }
                }
            }
        }
    }

    // MARK: - DuoLayout rules (never idiom / orientation based)

    func testTwoPanePlacementUsesAvailableSizeAndSizeClass() {
        // Duo inner portrait: 840 x 1040 -> width/height < 1.1 so stacked
        XCTAssertEqual(
            DuoLayout.twoPanePlacement(availableSize: CGSize(width: 840, height: 1040), horizontalSizeClass: .regular),
            .stackedVertical
        )
        // Duo inner landscape / wide Split View: 1100 x 780 -> side-by-side
        XCTAssertEqual(
            DuoLayout.twoPanePlacement(availableSize: CGSize(width: 1100, height: 780), horizontalSizeClass: .regular),
            .sideBySide
        )
        // Outer display portrait (compact) stays stacked.
        XCTAssertEqual(
            DuoLayout.twoPanePlacement(availableSize: CGSize(width: 390, height: 844), horizontalSizeClass: .compact),
            .stackedVertical
        )
        // Compact width overrides regular size class assumption at narrow width.
        XCTAssertEqual(
            DuoLayout.twoPanePlacement(availableSize: CGSize(width: 640, height: 500), horizontalSizeClass: .compact),
            .stackedVertical
        )
    }

    func testGridColumnCountIsEvenForFoldSafety() {
        XCTAssertEqual(DuoLayout.preferredGridColumnCount(availableSize: CGSize(width: 390, height: 844), horizontalSizeClass: .compact), 1)
        XCTAssertEqual(DuoLayout.preferredGridColumnCount(availableSize: CGSize(width: 840, height: 1100), horizontalSizeClass: .regular), 2)
        XCTAssertEqual(DuoLayout.preferredGridColumnCount(availableSize: CGSize(width: 1024, height: 1366), horizontalSizeClass: .regular), 2)
    }

    // MARK: - ReservedRegion avoidance

    func testCenterShiftsOutOfActiveFoldDivision() {
        let fold = CGRect(x: 490, y: 0, width: 20, height: 1000)
        let center = DuoLayout.adjustedCenterForFold(
            proposedCenter: CGPoint(x: 500, y: 400),
            elementHalfWidth: 26,
            containerWidth: 1000,
            foldRects: [fold]
        )
        XCTAssertFalse(fold.insetBy(dx: -20, dy: 0).contains(center), "adjusted center should move out of the fold corridor")

        // When not overlapping the fold, position is unchanged.
        let unchanged = DuoLayout.adjustedCenterForFold(
            proposedCenter: CGPoint(x: 200, y: 400),
            elementHalfWidth: 26,
            containerWidth: 1000,
            foldRects: [fold]
        )
        XCTAssertEqual(unchanged, CGPoint(x: 200, y: 400))
    }

    func testTorchAvoidsCameraOcclusionRegion() {
        let camera = CGRect(x: 10, y: 20, width: 44, height: 44)
        let adjusted = ReservedRegionSupport.centerAvoidingOcclusions(
            CGPoint(x: 32, y: 42),
            buttonRadius: 26,
            containerSize: CGSize(width: 800, height: 600),
            occlusions: [camera]
        )
        // The adjusted center must be outside the camera rect inflated by button radius + margin.
        let forbidden = camera.insetBy(dx: -(26 + 8), dy: -(26 + 8))
        XCTAssertFalse(forbidden.contains(adjusted), "torch button center still collides with camera occlusion")
    }
}
