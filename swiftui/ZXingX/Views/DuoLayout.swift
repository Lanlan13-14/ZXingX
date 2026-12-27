//
//  DuoLayout.swift
//  ZXingX (iOS) — iPhone Duo & iPad adaptive layout rules (Apple HIG compliant)
//
//  Apple guidance ("Designing for iPhone Duo" HIG + "Preparing your app for
//  iPhone Duo" + developer.apple.com/iphone-duo/prepare/):
//   1. NEVER size from UIScreen.main or hardcoded device dimensions; size from
//      the containing view / GeometryReader and re-evaluate on every size change.
//   2. NEVER use orientation (UIDevice.orientation, statusBarOrientation,
//      UIInterfaceOrientation / effectiveGeometry.interfaceOrientation) to pick
//      a layout. Compare available width vs height instead.
//   3. NEVER assume idiom or size class uniquely identifies a device:
//      - Do not branch on userInterfaceIdiom == .phone / .pad.
//      - Do not assume horizontalSizeClass == .regular means "iPad".
//      - iPhone Duo can produce any combination of compact/regular size classes.
//   4. Keep controls clear of reserved regions (outer camera, inner active camera,
//      and the center folding region when partially folded) and account for
//      asymmetry from vertical bars on the side.
//   5. Prefer an even number of columns in grids so content splits cleanly around
//      the center fold; avoid extreme layout jumps between poses.
//

import CoreGraphics
import SwiftUI

enum DuoLayout {

    /// Threshold (points) above which a single readable text column should not grow.
    static let readableColumnMaxWidth: CGFloat = 680

    /// A grid / two-column card layout requires at least this usable width so
    /// neither card becomes narrower than a comfortable touch target + text.
    static let twoColumnMinAvailableWidth: CGFloat = 700

    /// Generator split-view (input beside preview) requires a wider or side-by-side envelope.
    static let generatorSplitMinWidth: CGFloat = 840
    static let generatorSplitMinAspect: CGFloat = 1.1

    /// Layout placement for two peer regions (primary/secondary).
    enum TwoPanePlacement: Equatable {
        case stackedVertical
        case sideBySide
    }

    /// Pure decision for placing two peer regions side by side or stacked, using
    /// ONLY available width/height and size classes (never idiom or orientation).
    ///
    /// - Parameters:
    ///   - availableSize: bounds of the containing view / scene geometry.
    ///   - horizontalSizeClass: environment horizontal size class.
    ///   - compactSideBySideMinWidth: minimum width for side-by-side when compact width.
    static func twoPanePlacement(
        availableSize: CGSize,
        horizontalSizeClass: UserInterfaceSizeClass?,
        minWidth: CGFloat = generatorSplitMinWidth,
        minAspect: CGFloat = generatorSplitMinAspect
    ) -> TwoPanePlacement {
        guard availableSize.width > 0, availableSize.height > 0 else {
            return .stackedVertical
        }
        // Apple guidance: prefer standard size classes, while still checking the
        // concrete available space because iPhone Duo and Split View can yield
        // regular size class at narrow widths (or compact at wider widths).
        if horizontalSizeClass == .compact && availableSize.width < twoColumnMinAvailableWidth {
            return .stackedVertical
        }
        if availableSize.width >= minWidth && availableSize.width / availableSize.height >= minAspect {
            return .sideBySide
        }
        // Fold-safe intermediate: compact height (landscape phone) with enough width
        // can also go side-by-side even below generatorSplitMinWidth.
        if availableSize.width >= twoColumnMinAvailableWidth &&
            availableSize.width / availableSize.height >= 1.25 {
            return .sideBySide
        }
        return .stackedVertical
    }

    /// Whether a two-column card grid should be used for Home.
    /// Uses available width + size class, never device idiom.
    static func usesTwoColumnGrid(
        availableSize: CGSize,
        horizontalSizeClass: UserInterfaceSizeClass?
    ) -> Bool {
        guard availableSize.width >= twoColumnMinAvailableWidth else { return false }
        if horizontalSizeClass == .compact && availableSize.width < twoColumnMinAvailableWidth + 40 {
            return false
        }
        return true
    }

    /// Apple HIG ("Designing for iPhone Duo" → Grid layouts):
    /// Prefer an even number of columns so content divides cleanly around a fold.
    static func preferredGridColumnCount(availableSize: CGSize, horizontalSizeClass: UserInterfaceSizeClass?) -> Int {
        usesTwoColumnGrid(availableSize: availableSize, horizontalSizeClass: horizontalSizeClass) ? 2 : 1
    }

    /// Keep an element's center clear of an active center-fold division region.
    ///
    /// Given a proposed center (in container coordinates) and a set of active
    /// folding division rects (in the same coordinates), if the center falls
    /// inside (or too close to) the fold, shifts it horizontally into the wider
    /// adjacent half. Pure function, unit-testable on any Xcode version.
    static func adjustedCenterForFold(
        proposedCenter: CGPoint,
        elementHalfWidth: CGFloat,
        containerWidth: CGFloat,
        containerMinX: CGFloat = 0,
        foldRects: [CGRect],
        minimumClearance: CGFloat = 12
    ) -> CGPoint {
        var x = proposedCenter.x
        let containerMaxX = containerMinX + containerWidth
        for rect in foldRects where !rect.isEmpty {
            guard proposedCenter.y >= rect.minY - elementHalfWidth &&
                  proposedCenter.y <= rect.maxY + elementHalfWidth else { continue }
            let forbiddenMin = rect.minX - minimumClearance - elementHalfWidth * 0.35
            let forbiddenMax = rect.maxX + minimumClearance + elementHalfWidth * 0.35
            if x > forbiddenMin && x < forbiddenMax {
                let distToLeftHalf = abs(x - (forbiddenMin - 16))
                let rightCandidate = forbiddenMax + 16
                let leftCandidate = max(containerMinX + elementHalfWidth + 16, forbiddenMin - 16)
                let rightLimit = min(containerMaxX - elementHalfWidth - 16, rightCandidate)
                if distToLeftHalf < abs(rightLimit - x) {
                    x = leftCandidate
                } else {
                    x = rightLimit
                }
            }
        }
        return CGPoint(x: x, y: proposedCenter.y)
    }
}
