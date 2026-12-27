//
//  ReservedRegionSupport.swift
//  ZXingX (iOS) — iOS 27.1+ ReservedRegion bridge with safe fallback on older OSes
//
//  Apple HIG / "Preparing your app for iPhone Duo":
//  Reserved regions (folding division, outer camera occlusion, inner active
//  camera occlusion) tell custom layouts which parts of the view are temporarily
//  unavailable or split. We read them from GeometryProxy on iOS 27.1+ and pass
//  plain CGRect values into pure geometry functions so unit tests run anywhere.
//

import CoreGraphics
import SwiftUI

enum ReservedRegionSupport {

    struct Snapshot: Equatable {
        /// Active folding divisions (vertical regions across which content should not span).
        var divisions: [CGRect] = []
        /// Active occlusions (camera / hardware regions content should avoid).
        var occlusions: [CGRect] = []

        static let empty = Snapshot(divisions: [], occlusions: [])
    }

    /// Read active reserved regions from a SwiftUI GeometryProxy.
    /// Safe no-op returning `.empty` on iOS < 27.1 (and when compiled with an older SDK).
    static func snapshot(from proxy: GeometryProxy) -> Snapshot {
        #if compiler(>=6.4)
        if #available(iOS 27.1, macOS 27.1, *) {
            let divs = proxy.reservedRegions(kind: .division)
                .filter { $0.isActive }
                .map { $0.frame }
            let occs = proxy.reservedRegions(kind: .occlusion)
                .filter { $0.isActive }
                .map { $0.frame }
            return Snapshot(divisions: divs, occlusions: occs)
        }
        #endif
        return .empty
    }

    /// Given a proposed control center, nudge it clear of any active occlusion
    /// rectangle so buttons (torch / switch-camera) never sit under a camera cutout
    /// or active inner front-facing camera region.
    static func centerAvoidingOcclusions(
        _ proposed: CGPoint,
        buttonRadius: CGFloat,
        containerSize: CGSize,
        occlusions: [CGRect]
    ) -> CGPoint {
        var center = proposed
        for rect in occlusions where !rect.isEmpty {
            let dx = abs(center.x - rect.midX)
            let dy = abs(center.y - rect.midY)
            let minDistX = rect.width / 2 + buttonRadius + 8
            let minDistY = rect.height / 2 + buttonRadius + 8
            if dx < minDistX && dy < minDistY {
                // Push along the axis of least displacement.
                if (minDistX - dx) <= (minDistY - dy) {
                    if center.x >= rect.midX {
                        center.x = rect.maxX + buttonRadius + 8
                    } else {
                        center.x = rect.minX - buttonRadius - 8
                    }
                    center.x = min(max(center.x, buttonRadius + 8), containerSize.width - buttonRadius - 8)
                } else {
                    if center.y >= rect.midY {
                        center.y = rect.maxY + buttonRadius + 8
                    } else {
                        center.y = rect.minY - buttonRadius - 8
                    }
                    center.y = min(max(center.y, buttonRadius + 8), containerSize.height - buttonRadius - 8)
                }
            }
        }
        return center
    }
}
