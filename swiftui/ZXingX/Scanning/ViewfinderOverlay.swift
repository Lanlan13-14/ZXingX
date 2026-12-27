//
//  ViewfinderOverlay.swift
//  ZXingX (iOS)
//
//  Renders viewfinder masks, corner brackets, laser sweep, tip label and torch
//  button from ScannerOverlayGeometry (container-size & reserved-region aware).
//

import SwiftUI

struct ViewfinderOverlay: View {

    let mode: ScanMode
    let previewSize: CGSize
    let horizontalSizeClass: UserInterfaceSizeClass?
    let safeArea: EdgeInsets
    let occlusions: [CGRect]
    let foldDivisions: [CGRect]
    let resultPoint: CGPoint?
    let torchOn: Bool
    let fillLightAvailable: Bool
    let showsSwitchCameraButton: Bool
    let onToggleTorch: () -> Void

    @State private var laserProgress: CGFloat = 0

    private var geometry: ScannerOverlayGeometry {
        ScannerOverlayGeometry.compute(
            isFullScreenMode: mode == .qrFullScreen,
            hasTipLabel: mode == .qrBox,
            showsTorch: fillLightAvailable,
            showsSwitchCamera: showsSwitchCameraButton,
            size: previewSize,
            horizontalSizeClass: horizontalSizeClass,
            safeArea: safeArea,
            occlusions: occlusions,
            foldDivisions: foldDivisions
        )
    }

    var body: some View {
        let geo = geometry
        let frame = geo.frame
        ZStack {
            if mode == .qrFullScreen {
                popularFrame(frame)
                laserLine(in: frame)
            } else {
                dimMask(hole: frame)
                cornerBrackets(frame)
                if mode == .qrBox {
                    gridLaser(in: frame)
                } else {
                    laserLine(in: frame)
                }
                if mode == .qrBox, let tipCenter = geo.tipCenter {
                    Text("将二维码放入框内，即可自动扫描")
                        .font(.system(size: 15))
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.6), radius: 2, y: 1)
                        .position(x: tipCenter.x, y: tipCenter.y)
                }
            }

            if let point = resultPoint {
                Circle()
                    .fill(Color.accentColor)
                    .frame(width: 20, height: 20)
                    .overlay(Circle().stroke(.white, lineWidth: 2))
                    .position(point)
            }

            if fillLightAvailable, let torchCenter = geo.torchCenter {
                Button(action: onToggleTorch) {
                    Image(systemName: torchOn ? "flashlight.on.fill" : "flashlight.off.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(torchOn ? Color.accentColor : .white)
                        .frame(width: 52, height: 52)
                        .background(.black.opacity(0.35), in: Circle())
                        .contentShape(Circle())
                }
                .accessibilityLabel("闪光灯")
                .position(x: torchCenter.x, y: torchCenter.y)
            }
        }
        .onAppear { startLaser() }
    }

    // MARK: - Pieces

    private func dimMask(hole: CGRect) -> some View {
        Rectangle()
            .fill(Color.black.opacity(0.45))
            .mask(
                ZStack {
                    Rectangle()
                    RoundedRectangle(cornerRadius: 4)
                        .frame(width: hole.width, height: hole.height)
                        .position(x: hole.midX, y: hole.midY)
                        .blendMode(.destinationOut)
                }
                .compositingGroup()
            )
    }

    private func cornerBrackets(_ frame: CGRect, color: Color = .white) -> some View {
        Canvas { context, _ in
            let arm: CGFloat = 24
            let width: CGFloat = 4
            var path = Path()
            let left = frame.minX, right = frame.maxX
            let top = frame.minY, bottom = frame.maxY
            path.move(to: CGPoint(x: left, y: top + arm)); path.addLine(to: CGPoint(x: left, y: top)); path.addLine(to: CGPoint(x: left + arm, y: top))
            path.move(to: CGPoint(x: right - arm, y: top)); path.addLine(to: CGPoint(x: right, y: top)); path.addLine(to: CGPoint(x: right, y: top + arm))
            path.move(to: CGPoint(x: left, y: bottom - arm)); path.addLine(to: CGPoint(x: left, y: bottom)); path.addLine(to: CGPoint(x: left + arm, y: bottom))
            path.move(to: CGPoint(x: right - arm, y: bottom)); path.addLine(to: CGPoint(x: right, y: bottom)); path.addLine(to: CGPoint(x: right, y: bottom - arm))
            context.stroke(path, with: .color(color), lineWidth: width)
        }
    }

    private func popularFrame(_ frame: CGRect) -> some View {
        cornerBrackets(frame, color: .white)
    }

    private func laserLine(in frame: CGRect) -> some View {
        let y = frame.minY + 8 + max(0, frame.height - 16) * laserProgress
        return RoundedRectangle(cornerRadius: 1)
            .fill(Color.accentColor)
            .frame(width: max(0, frame.width - 24), height: 2)
            .shadow(color: Color.accentColor.opacity(0.8), radius: 4)
            .position(x: frame.midX, y: y)
    }

    private func gridLaser(in frame: CGRect) -> some View {
        let gridHeight: CGFloat = min(56, max(24, frame.height * 0.3))
        let travel = max(0, frame.height - 16 - gridHeight)
        let y = frame.minY + 8 + travel * laserProgress + gridHeight / 2
        return Canvas { context, _ in
            var path = Path()
            let step: CGFloat = 8
            let left = frame.minX + 12, right = max(frame.minX + 12, frame.maxX - 12)
            let top = y - gridHeight / 2, bottom = y + gridHeight / 2
            var x = left
            while x <= right {
                path.move(to: CGPoint(x: x, y: top))
                path.addLine(to: CGPoint(x: x, y: bottom))
                x += step
            }
            var gy = top
            while gy <= bottom {
                path.move(to: CGPoint(x: left, y: gy))
                path.addLine(to: CGPoint(x: right, y: gy))
                gy += step
            }
            context.stroke(path, with: .color(.accentColor.opacity(0.55)), lineWidth: 0.5)
        }
    }

    private func startLaser() {
        laserProgress = 0
        withAnimation(.linear(duration: 1.6).repeatForever(autoreverses: true)) {
            laserProgress = 1
        }
    }
}
