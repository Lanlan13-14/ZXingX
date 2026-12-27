//
//  HomeView.swift
//  ZXingX (iOS)
//
//  Apple iPhone Duo & iPad adaptive home screen:
//  - Layout decisions use horizontalSizeClass + available container size from
//    GeometryReader — NEVER userInterfaceIdiom, UIScreen.main, or interfaceOrientation
//    (per Apple "Preparing your app for iPhone Duo").
//  - Compact / narrow envelope: inset-grouped List (unchanged iPhone look).
//  - Wide envelope (Duo inner display, iPad, wide Split View): an even-column
//    (2-column) card grid, placed inside DuoArrangementContainer so on iOS 27.1
//    ArrangementView keeps panes clear of the center folding region.
//  - Uses system NavigationStack navigation bar so on iPhone Duo the system
//    presents navigation controls vertically on the side when appropriate.
//

import PhotosUI
import SwiftUI

struct HomeView: View {

    @EnvironmentObject private var router: Router
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var pickedItem: PhotosPickerItem?

    var body: some View {
        NavigationStack(path: $router.path) {
            GeometryReader { proxy in
                let available = proxy.size
                let twoColumns = DuoLayout.usesTwoColumnGrid(
                    availableSize: available,
                    horizontalSizeClass: horizontalSizeClass
                )
                ZStack {
                    Color(uiColor: .systemGroupedBackground)
                        .ignoresSafeArea()

                    if twoColumns {
                        wideCardLayout
                    } else {
                        compactList
                            .frame(maxWidth: 680)
                            .frame(maxWidth: .infinity)
                    }
                }
            }
            .navigationTitle("扫一扫")
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .scan(let mode):
                    ScannerView(mode: mode)
                case .result(let text):
                    ScanResultView(text: text)
                case .generateQR:
                    CodeGeneratorView(isQRCode: true, title: "生成二维码")
                case .generateBarcode:
                    CodeGeneratorView(isQRCode: false, title: "生成条形码")
                }
            }
        }
    }

    // MARK: - Compact single-column list (outer display portrait / narrow split)

    private var compactList: some View {
        List {
            Section("扫描") {
                actionLink(icon: "barcode.viewfinder", title: "连续扫码", description: "识别多种一维码与二维码", route: .scan(.continuous))
                actionLink(icon: "qrcode.viewfinder", title: "扫二维码", description: "仅识别二维码，更快更准", route: .scan(.qrBox))
                actionLink(icon: "viewfinder", title: "全屏识别", description: "全画面识别二维码", route: .scan(.qrFullScreen))
                photoRow
            }
            Section("生成") {
                actionLink(icon: "qrcode", title: "生成二维码", description: "输入文字或链接，生成可扫二维码", route: .generateQR)
                actionLink(icon: "barcode", title: "生成条形码", description: "输入内容，生成 CODE_128 条码", route: .generateBarcode)
            }
        }
        .scrollContentBackground(.hidden)
    }

    // MARK: - Wide layout: two peer regions (scan group | generate group) via ArrangementView

    private var wideCardLayout: some View {
        GeometryReader { geo in
            let placement: DuoLayout.TwoPanePlacement = geo.size.width >= 920
                ? .sideBySide
                : .stackedVertical
            let columns = [
                GridItem(.flexible(), spacing: 14),
                GridItem(.flexible(), spacing: 14)
            ]

            ScrollView {
                DuoArrangementContainer(placement: placement) {
                    // Primary pane: 扫描 (4 items → 2×2 even grid)
                    VStack(alignment: .leading, spacing: 12) {
                        sectionHeader("扫描")
                        LazyVGrid(columns: columns, spacing: 14) {
                            gridCard(icon: "barcode.viewfinder", title: "连续扫码", description: "识别多种一维码与二维码", route: .scan(.continuous))
                            gridCard(icon: "qrcode.viewfinder", title: "扫二维码", description: "仅识别二维码，更快更准", route: .scan(.qrBox))
                            gridCard(icon: "viewfinder", title: "全屏识别", description: "全画面识别二维码", route: .scan(.qrFullScreen))
                            PhotosPicker(selection: $pickedItem, matching: .images, photoLibrary: .shared()) {
                                cardLabel(icon: "photo", title: "相册识别", description: "从图片中识别条码")
                            }
                            .buttonStyle(.plain)
                        }
                    }
                } secondary: {
                    // Secondary pane: 生成 (2 items → 2×1 even grid)
                    VStack(alignment: .leading, spacing: 12) {
                        sectionHeader("生成")
                        LazyVGrid(columns: columns, spacing: 14) {
                            gridCard(icon: "qrcode", title: "生成二维码", description: "输入文字或链接，生成可扫二维码", route: .generateQR)
                            gridCard(icon: "barcode", title: "生成条形码", description: "输入内容，生成 CODE_128 条码", route: .generateBarcode)
                        }
                    }
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 20)
                .frame(maxWidth: 1080)
                .frame(maxWidth: .infinity)
            }
            .onChange(of: pickedItem) { item in
                handlePickedItemChange(item)
            }
        }
    }

    private func sectionHeader(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(Color(uiColor: .secondaryLabel))
            .padding(.leading, 4)
    }

    private func gridCard(icon: String, title: String, description: String, route: Route) -> some View {
        NavigationLink(value: route) {
            cardLabel(icon: icon, title: title, description: description)
        }
        .buttonStyle(.plain)
    }

    private func cardLabel(icon: String, title: String, description: String) -> some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color(uiColor: .secondarySystemFill))
                    .frame(width: 46, height: 46)
                Image(systemName: icon)
                    .font(.system(size: 21))
                    .foregroundStyle(Color(uiColor: .label))
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color(uiColor: .label))
                Text(description)
                    .font(.system(size: 12))
                    .foregroundStyle(Color(uiColor: .secondaryLabel))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            Spacer(minLength: 6)
            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color(uiColor: .tertiaryLabel))
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 88, alignment: .leading)
        .background(
            Color(uiColor: .secondarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
    }

    // MARK: - Compact rows

    private func actionLink(icon: String, title: String, description: String, route: Route) -> some View {
        NavigationLink(value: route) {
            rowLabel(icon: icon, title: title, description: description)
        }
    }

    private var photoRow: some View {
        PhotosPicker(
            selection: $pickedItem,
            matching: .images,
            photoLibrary: .shared()
        ) {
            HStack {
                rowLabel(icon: "photo", title: "相册识别", description: "从图片中识别条码")
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color(uiColor: .tertiaryLabel))
            }
        }
    }

    private func rowLabel(icon: String, title: String, description: String) -> some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color(uiColor: .secondarySystemFill))
                    .frame(width: 36, height: 36)
                Image(systemName: icon)
                    .font(.system(size: 17))
                    .foregroundStyle(Color(uiColor: .label))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 16))
                    .foregroundStyle(Color(uiColor: .label))
                Text(description)
                    .font(.system(size: 12))
                    .foregroundStyle(Color(uiColor: .secondaryLabel))
            }
        }
        .padding(.vertical, 4)
    }

    // MARK: - Photo decode (single handler for all pickers)

    private func handlePickedItemChange(_ item: PhotosPickerItem?) {
        guard let item else { return }
        pickedItem = nil
        Task { await handlePickedPhoto(item) }
    }

    private func handlePickedPhoto(_ item: PhotosPickerItem) async {
        guard let data = try? await item.loadTransferable(type: Data.self),
              let image = UIImage(data: data) else { return }
        let text = await ImageCodeReader.readCode(from: image)
        if PaymentQrRouter.openIfPaymentQr(text) { return }
        router.open(.result(text ?? ""))
    }
}
