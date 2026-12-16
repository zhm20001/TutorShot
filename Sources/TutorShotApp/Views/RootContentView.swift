import SwiftUI
import TutorShotCore
import UniformTypeIdentifiers

public struct RootContentView: View {
    @Bindable public var state: AppState

    public init(state: AppState) {
        self.state = state
    }

    public var body: some View {
        Group {
            switch state.windowMode {
            case .studio:
                StudioWorkbenchView(state: state)
            case .miniCapture:
                MiniCaptureView(state: state)
            }
        }
        .overlay {
            if state.isImageDropTargeted {
                dropImportOverlay
            }
        }
        .overlay(alignment: .bottom) {
            feedbackOverlay
        }
        .onDrop(of: [UTType.fileURL], isTargeted: $state.isImageDropTargeted) { providers in
            state.handleDroppedFileProviders(providers)
        }
    }

    private var dropImportOverlay: some View {
        ZStack {
            Color.black.opacity(0.45)
            VStack(spacing: 10) {
                Image(systemName: "photo.badge.plus")
                    .font(.system(size: 36, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                Text("松开即可导入本地图片")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                Text("支持一次拖入多张 PNG / JPG / HEIC / WebP / TIFF 到「\(state.activeProject?.name ?? "当前教程")」")
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.8))
            }
            .padding(.horizontal, 32)
            .padding(.vertical, 24)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color(NSColor.windowBackgroundColor).opacity(0.92))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [8, 5]))
                    )
                    .shadow(radius: 16)
            )
            .padding(24)
        }
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private var feedbackOverlay: some View {
        if let err = state.errorMessage {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.yellow)
                Text(err)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white)
                    .lineLimit(3)
                Spacer(minLength: 4)
                if err.contains("辅助功能") {
                    Button("打开设置") { PermissionManager.openAccessibilitySettings() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.mini)
                } else if err.contains("屏幕录制") {
                    Button("打开设置") { PermissionManager.openScreenRecordingSettings() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.mini)
                }
                Button {
                    state.clearMessages()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white.opacity(0.8))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.red.opacity(0.88))
                    .shadow(radius: 8)
            )
            .padding(12)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        } else if let status = state.statusMessage {
            HStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                Text(status)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white)
                    .lineLimit(2)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(
                Capsule()
                    .fill(Color.black.opacity(0.82))
                    .overlay(Capsule().stroke(Color.white.opacity(0.14), lineWidth: 1))
                    .shadow(radius: 6)
            )
            .padding(.bottom, 12)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}

public struct PermissionBannerView: View {
    public let status: PermissionStatus
    public let compact: Bool
    public let onRefresh: () -> Void

    public var body: some View {
        if !status.allGranted {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: "lock.shield.fill")
                        .foregroundStyle(.orange)
                    Text(compact ? "需授予抓图权限" : "仅软件内调窗与抓图需开启权限（离线编辑、标注与导出可直接使用，按 ⌘R 可同步 CLI 截图）：")
                        .font(.system(size: 11, weight: .semibold))
                    Spacer()
                    Button("刷新") { onRefresh() }
                        .buttonStyle(.link)
                        .font(.system(size: 11))
                }

                HStack(spacing: 8) {
                    if !status.accessibilityGranted {
                        Button {
                            PermissionManager.requestAccessibilityPrompt()
                            PermissionManager.openAccessibilitySettings()
                        } label: {
                            Label("授权辅助功能", systemImage: "macwindow.on.rectangle")
                                .font(.system(size: 11))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    if !status.screenRecordingGranted {
                        Button {
                            PermissionManager.requestScreenRecordingPrompt()
                            PermissionManager.openScreenRecordingSettings()
                        } label: {
                            Label("授权屏幕录制", systemImage: "record.circle")
                                .font(.system(size: 11))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
            }
            .padding(10)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.orange.opacity(0.12))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(Color.orange.opacity(0.35), lineWidth: 1)
                    )
            )
        }
    }
}

public extension Color {
    init(rgba: ColorRGBA) {
        self.init(.sRGB, red: rgba.r, green: rgba.g, blue: rgba.b, opacity: rgba.a)
    }

    var toColorRGBA: ColorRGBA {
        ColorRGBA(nsColor: NSColor(self))
    }
}
