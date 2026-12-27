//
//  ShareSheet.swift
//  ZXingX (iOS)
//
//  UIActivityViewController bridge — the standard iOS share sheet.
//
//  Adaptive presentation: SwiftUI's `.sheet(item:)` handles formSheet/sheet
//  presentation on iPad and iPhone Duo (and adapts to reserved fold regions
//  automatically). If UIKit presents the controller in popover style, only
//  `sourceView`/`sourceRect` are configured — never a detached `barButtonItem`,
//  because UIKit ignores `sourceView` whenever `barButtonItem` is non-nil.
//

import SwiftUI
import UIKit

struct ShareSheet: UIViewControllerRepresentable {

    let activityItems: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: activityItems, applicationActivities: nil)
        if let popover = controller.popoverPresentationController {
            popover.barButtonItem = nil
            popover.sourceView = controller.view
            popover.sourceRect = CGRect(x: 0, y: 0, width: 1, height: 1)
            popover.permittedArrowDirections = []
        }
        return controller
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {
        guard let popover = uiViewController.popoverPresentationController else { return }
        if popover.barButtonItem == nil, popover.sourceView == nil {
            popover.sourceView = uiViewController.view
        }
    }
}
