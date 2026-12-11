import SwiftUI
import TutorShotCore

public struct ShotGallerySidebar: View {
    @Bindable public var state: AppState

    public init(state: AppState) {
        self.state = state
    }

    public var body: some View {
        VStack(spacing: 0) {
            projectHeader
            Divider()
            shotList
            Divider()
            footerActions
        }
        .background(Color(NSColor.controlBackgroundColor))
        .sheet(isPresented: $state.showingNewProjectSheet) {
            VStack(alignment: .leading, spacing: 14) {
                Text("新建教程图集")
                    .font(.headline)
                TextField("例如：Orca 快捷键入门教程", text: $state.newProjectNameDraft)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 280)
                    .onSubmit { commitNewProject() }
                HStack {
                    Spacer()
                    Button("取消") { state.showingNewProjectSheet = false }
                    Button("创建") { commitNewProject() }
                        .buttonStyle(.borderedProminent)
                }
            }
            .padding(20)
        }
    }

    private var projectHeader: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text("教程图集")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    state.newProjectNameDraft = ""
                    state.showingNewProjectSheet = true
                } label: {
                    Image(systemName: "folder.badge.plus")
                        .font(.system(size: 12))
                }
                .buttonStyle(.borderless)
                .help("新建教程图集")
            }

            Picker("", selection: Binding(
                get: { state.activeProjectID },
                set: { state.selectProject($0) }
            )) {
                ForEach(state.projects) { project in
                    Text("\(project.name) (\(project.shots.count))").tag(project.id)
                }
            }
            .labelsHidden()
            .frame(maxWidth: .infinity)
        }
        .padding(10)
    }

    @ViewBuilder
    private var shotList: some View {
        if let project = state.activeProject, !project.shots.isEmpty {
            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(Array(project.shots.enumerated()), id: \.element.id) { index, shot in
                        shotCard(shot: shot, index: index, total: project.shots.count)
                    }
                }
                .padding(8)
            }
        } else {
            VStack(spacing: 10) {
                Spacer()
                Image(systemName: "photo.on.rectangle.angled")
                    .font(.system(size: 28))
                    .foregroundStyle(.tertiary)
                Text("暂无截图")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                Text("选择目标窗口后按 ⌥⌘S 即可开始抓取")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    .multilineTextAlignment(.center)
                Spacer()
            }
            .padding(16)
        }
    }

    private func shotCard(shot: Shot, index: Int, total: Int) -> some View {
        let isSelected = state.selectedShotID == shot.id
        return VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .topLeading) {
                if let thumb = state.thumbnailCache[shot.id] {
                    Image(nsImage: thumb)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: .infinity, minHeight: 74, maxHeight: 106)
                        .background(Color.black.opacity(0.15))
                        .clipShape(RoundedRectangle(cornerRadius: 5))
                } else {
                    RoundedRectangle(cornerRadius: 5)
                        .fill(Color.primary.opacity(0.06))
                        .frame(height: 80)
                }

                Text(String(format: "%02d", index + 1))
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(isSelected ? Color.accentColor : Color.black.opacity(0.68)))
                    .padding(5)
            }

            HStack(spacing: 4) {
                if state.renamingShotID == shot.id {
                    TextField("标题", text: $state.renameShotDraft)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11))
                        .onSubmit {
                            state.renameShot(id: shot.id, newTitle: state.renameShotDraft)
                            state.renamingShotID = nil
                        }
                } else {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(shot.title)
                            .font(.system(size: 11, weight: .medium))
                            .lineLimit(1)
                        Text("\(shot.sourceAppName) · \(shot.annotations.count) 标注")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 2)
                if isSelected {
                    Menu {
                        Button("重命名") {
                            state.renameShotDraft = shot.title
                            state.renamingShotID = shot.id
                        }
                        Button("复制 PNG") {
                            state.copyShotToClipboard(shot)
                        }
                        Divider()
                        if index > 0 {
                            Button("上移一步") { state.moveShot(id: shot.id, direction: -1) }
                        }
                        if index < total - 1 {
                            Button("下移一步") { state.moveShot(id: shot.id, direction: 1) }
                        }
                        Divider()
                        Button("删除截图", role: .destructive) {
                            state.deleteShot(id: shot.id)
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    .menuStyle(.borderlessButton)
                    .frame(width: 18)
                }
            }
        }
        .padding(7)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isSelected ? Color.accentColor.opacity(0.14) : Color.primary.opacity(0.03))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(isSelected ? Color.accentColor : Color.primary.opacity(0.08), lineWidth: isSelected ? 1.5 : 1)
                )
        )
        .contentShape(Rectangle())
        .onTapGesture {
            state.selectShot(shot.id)
        }
    }

    private var footerActions: some View {
        VStack(spacing: 6) {
            Button {
                state.batchExportProjectWithPanel()
            } label: {
                Label("批量导出本教程", systemImage: "square.and.arrow.up.on.square")
                    .font(.system(size: 12, weight: .medium))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.regular)
            .disabled((state.activeProject?.shots.isEmpty ?? true))
        }
        .padding(10)
    }

    private func commitNewProject() {
        state.createProject(name: state.newProjectNameDraft)
        state.showingNewProjectSheet = false
    }
}
