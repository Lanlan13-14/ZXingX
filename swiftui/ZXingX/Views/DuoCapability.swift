//
//  DuoCapability.swift
//  ZXingX (iOS) — capability-based detection of folding-hinge hardware
//
//  Apple guidance ("Preparing your app for iPhone Duo"):
//  - Do not detect iPhone Duo by device model strings (utsname), UIScreen size,
//    userInterfaceIdiom, or size classes alone.
//  - Reserved regions expose the physical folding division of the device:
//    query `.division` with `[.includeInactive]` — on a foldable hinge device the
//    folding region is reported even when fully flat (inactive); on a single-
//    display iPhone / iPad no folding division exists.
//
//  Used by AppDelegate to allow full four-orientation support on iPhone Duo
//  (outer display tent/landscape poses + inner display) while keeping ordinary
//  iPhones portrait-only (preserving existing behavior for non-folding iPhones).
//

import SwiftUI
import UIKit

@MainActor
enum DuoCapability {

    private static var cachedHasFoldingDivision: Bool?

    /// Returns true when the current device's window has a folding-division
    /// reserved region. Result is cached for the process lifetime.
    static func hasFoldingHinge(in window: UIWindow? = nil) -> Bool {
        if let cached = cachedHasFoldingDivision { return cached }
        #if compiler(>=6.4)
        if #available(iOS 27.1, *) {
            let targetWindow: UIView? = window ?? foregroundWindow()
            guard let view = targetWindow else {
                // Window not yet attached; allow next call to evaluate.
                return false
            }
            let regions = view.reservedRegions(kind: .division, options: [.includeInactive])
            let found = !regions.isEmpty
            cachedHasFoldingDivision = found
            return found
        }
        #endif
        return false
    }

    private static func foregroundWindow() -> UIWindow? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
            .first(where: { $0.rootViewController != nil })
    }
}
