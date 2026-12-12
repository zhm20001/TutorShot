import AppKit
import SwiftUI
import TutorShotCore

public struct CompositeCanvasView: View {
    @Bindable public var state: AppState

    public init(state: AppState) {
        self.state = state
    }

    public var body: some View {
        VStack(spacing: 0) {
            if let comp = state.selectedComposite {
                compositeHeaderStrip(comp)
                Divider()
            }

            GeometryReader { geo in
                ZStack {
                    Color(NSColor(calibratedWhite: 0.14, alpha: 1.0))

                    if let cgImage = state.renderedCompositeImage {
                        let nsImage = NSImage(
                            cgImage: cgImage,
                            size: NSSize(width: cgImage.width, height: cgImage.height)
                        )
                        if state.fitToWindow {
                            Image(nsImage: nsImage)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .shadow(color: .black.opacity(0.45), radius: 18, x: 0, y: 6)
                                .padding(26)
                                .frame(width: geo.size.width, height: geo.size.height)
                        } else {
                            let scale = max(0.25, state.zoomLevel / (NSScreen.main?.backingScaleFactor ?? 2.0))
                            let drawW = CGFloat(cgImage.width) * scale
                            let drawH = CGFloat(cgImage.height) * scale
                            ScrollView([.horizontal, .vertical]) {
                                Image(nsImage: nsImage)
                                    .resizable()
                                    .frame(width: drawW, height: drawH)
                                    .shadow(color: .black.opacity(0.45), radius: 18, x: 0, y: 6)
                                    .padding(28)
                                    .frame(
                                        minWidth: geo.size.width,
                                        minHeight: geo.size.height
                                    )
                            }
                        }
                    } else {
                        VStack(spacing: 10) {
                            Image(systemName: "rectangle.3.group")
                                .font(.system(size: 36))
                                .foregroundStyle(.secondary)
                            Text("步骤拼图暂无可用子图")
                                .font(.system(size: 13))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }

    private func compositeHeaderStrip(_ composite: CompositeShot) -> some View {
        HStack(spacing: 10) {
            Label("步骤拼图模式", systemImage: "rectangle.3.group.fill")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.purple)

            Text(composite.title)
                .font(.system(size: 11, weight: .medium))
                .lineLimit(1)

            Text("\(composite.style.layout.displayName) · \(composite.tiles.count) 图")
                .font(.system(size: 10, weight: .medium))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Capsule().fill(Color.purple.opacity(0.14)))
                .foregroundStyle(.purple)

            Spacer()

            Text("提示：回单图改红框/光标/裁切后，拼图会自动实时同步")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(Color.purple.opacity(0.06))
    }
}
