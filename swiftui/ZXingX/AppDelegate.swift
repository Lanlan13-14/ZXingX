//
//  AppDelegate.swift
//  ZXingX (iOS)
//
//  Handles:
//  - Home Screen quick action "扫一扫" (unchanged).
//  - iPhone Duo orientation policy per Apple HIG & Tech Talk 111461:
//      * Ordinary iPhone (single display): keeps portrait-only (matches Info.plist).
//      * iPhone Duo (folding hinge detected via ReservedRegion): supports all
//        four orientations so outer-display tent/landscape poses and the inner
//        display work naturally (inner display adapts regardless of plist).
//      * iPad: supports all four orientations (already in Info.plist ~ipad).
//

import SwiftUI
import UIKit

final class AppDelegate: NSObject, UIApplicationDelegate {

    /// Quick action type declared in Info.plist UIApplicationShortcutItems.
    static let quickScanType = "com.lanlan13.zxingx.quickscan"

    var router: Router? {
        didSet { flushPendingIfPossible() }
    }

    private var pendingQuickScan = false

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        if let item = launchOptions?[.shortcutItem] as? UIApplicationShortcutItem,
           item.type == AppDelegate.quickScanType {
            pendingQuickScan = true
            return false
        }
        return true
    }

    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        if let item = options.shortcutItem, item.type == AppDelegate.quickScanType {
            pendingQuickScan = true
        }
        let config = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        return config
    }

    func application(
        _ application: UIApplication,
        performActionFor shortcutItem: UIApplicationShortcutItem,
        completionHandler: @escaping (Bool) -> Void
    ) {
        guard shortcutItem.type == AppDelegate.quickScanType else {
            completionHandler(false)
            return
        }
        pendingQuickScan = true
        flushPendingIfPossible()
        completionHandler(true)
    }

    /// Dynamic orientation mask: iPad and folding-hinge devices (iPhone Duo)
    /// allow all four orientations; ordinary single-display iPhones stay portrait-only.
    /// UIApplicationDelegate callbacks are invoked on the main thread.
    @MainActor
    func application(
        _ application: UIApplication,
        supportedInterfaceOrientationsFor window: UIWindow?
    ) -> UIInterfaceOrientationMask {
        if DuoCapability.hasFoldingHinge(in: window) {
            return .all
        }
        // iPad keeps its Info.plist ~ipad orientations (all); ordinary iPhone -> portrait.
        if let window {
            let h = window.traitCollection.horizontalSizeClass
            let v = window.traitCollection.verticalSizeClass
            if h == .regular && v == .regular {
                return .all
            }
            // Size-class may be compact during transitional launch on iPad; use Info.plist
            // default by falling back to idiom for orientation permission only (never layout).
            if window.traitCollection.userInterfaceIdiom == .pad {
                return .all
            }
        }
        return .portrait
    }

    private func flushPendingIfPossible() {
        guard pendingQuickScan, let router else { return }
        pendingQuickScan = false
        Task { @MainActor in router.openQuickScan() }
    }
}
