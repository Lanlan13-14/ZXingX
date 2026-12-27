//
//  DuoArrangementContainer.swift
//  ZXingX (iOS) — two-region adaptive container for iPhone Duo / iPad / iPhone
//
//  Implements Apple's HIG guidance:
//  - Prefer standard containers / arrangement views that adapt to folds and
//    reserved regions rather than hardcoded HStack/VStack splits.
//  - On iOS 27.1+ (compiled with Swift 6.4 / Xcode 27.1), use `ArrangementView`
//    with `.split` arrangement so the system keeps primary and secondary content
//    clear of the center folding region when the device is partially folded.
//  - On older OSes, fall back to standard size-driven layout (never orientation
//    or idiom based).
//

import SwiftUI

struct DuoArrangementContainer<Primary: View, Secondary: View>: View {

    private let primary: Primary
    private let secondary: Secondary
    private let placement: DuoLayout.TwoPanePlacement

    init(
        placement: DuoLayout.TwoPanePlacement,
        @ViewBuilder primary: () -> Primary,
        @ViewBuilder secondary: () -> Secondary
    ) {
        self.placement = placement
        self.primary = primary()
        self.secondary = secondary()
    }

    @ViewBuilder
    var body: some View {
        #if compiler(>=6.4)
        if #available(iOS 27.1, macOS 27.1, *) {
            ArrangementView {
                primary
            } secondary: {
                secondary
            }
            .arrangementViewStyle(arrangementStyleForPlacement)
        } else {
            fallbackLayout
        }
        #else
        fallbackLayout
        #endif
    }

    #if compiler(>=6.4)
    @available(iOS 27.1, macOS 27.1, *)
    private var arrangementStyleForPlacement: SplitArrangementViewStyle {
        switch placement {
        case .sideBySide:
            return SplitArrangementViewStyle().axes(.horizontal)
        case .stackedVertical:
            return SplitArrangementViewStyle().axes(.vertical)
        }
    }
    #endif

    @ViewBuilder
    private var fallbackLayout: some View {
        switch placement {
        case .sideBySide:
            HStack(alignment: .top, spacing: 24) {
                primary.frame(maxWidth: .infinity, alignment: .topLeading)
                secondary.frame(maxWidth: .infinity, alignment: .topLeading)
            }
        case .stackedVertical:
            VStack(alignment: .leading, spacing: 20) {
                primary
                secondary
            }
        }
    }
}
