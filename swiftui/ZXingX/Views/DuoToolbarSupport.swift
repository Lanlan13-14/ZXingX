//
//  DuoToolbarSupport.swift
//  ZXingX (iOS) — iOS 27.1 vertical toolbar environment reader
//
//  Apple HIG ("Designing for iPhone Duo") & "Adjusting bar behavior on iPhone Duo":
//  - Prefer system-provided bars so the system moves navigation and action items
//    to the vertical axis on the side automatically when appropriate.
//  - When a custom layout needs to know whether bars are vertical, read the
//    `toolbarVerticalEdge` environment value rather than checking orientation
//    or device model.
//

import SwiftUI

struct ToolbarVerticalEdgeReader: View {
    private let content: (HorizontalEdge?) -> AnyView

    init<C: View>(@ViewBuilder content: @escaping (HorizontalEdge?) -> C) {
        self.content = { value in AnyView(content(value)) }
    }

    @ViewBuilder
    var body: some View {
        #if compiler(>=6.4)
        if #available(iOS 27.1, macOS 27.1, *) {
            VerticalEdgeReader27(content: content)
        } else {
            content(nil)
        }
        #else
        content(nil)
        #endif
    }
}

#if compiler(>=6.4)
@available(iOS 27.1, macOS 27.1, *)
private struct VerticalEdgeReader27: View {
    @Environment(\.toolbarVerticalEdge) private var toolbarVerticalEdge
    let content: (HorizontalEdge?) -> AnyView

    var body: some View {
        content(toolbarVerticalEdge)
    }
}
#endif
