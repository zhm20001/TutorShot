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
            galleryScrollList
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
                    state.importImagesWithPanel()
                } label: {
                    Image(systemName: "photo.badge.plus")
                        .font(.system(size: 12))
                }
                .buttonStyle(.borderless)
                .help("导入本地图片 (⌘I)")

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

            // Multi-select stitching bar
            if let proj = state.activeProject, proj.shots.count >= 2 {
                HStack(spacing: 6) {
                    Button {
                        state.toggleMultiSelectMode()
                    } label: {
                        Label(
                            state.isMultiSelectMode ? "取消多选" : "多选拼接",
                            systemImage: state.isMultiSelectMode ? "xmark.circle" : "checklist"
                        )
                        .font(.system(size: 11, weight: .medium))
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .tint(state.isMultiSelectMode ? .purple : .secondary)
                    .controlSize(.small)
                    .help("按顺序勾选 2~6 张截图，合并为横向/宫格/纵向步骤拼图")

                    if !state.isMultiSelectMode {
                        Button {
                            state.createQuickCompositeFromRecent(count: min(3, proj.shots.count))
                        } label: {
                            Label("拼最近\(min(3, proj.shots.count))张", systemImage: "rectangle.3.group")
                                .font(.system(size: 11))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .help("直接把最近拍摄的几张图合并为步骤拼图")
                    }
                }
            }

            if state.hasLockedCrop {
                HStack(spacing: 5) {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 9))
                        .foregroundStyle(.orange)
                    Text("已锁定连拍裁切区")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.orange)
                    Spacer()
                    Button("解除") {
                        state.clearLockedCropTemplate()
                    }
                    .buttonStyle(.link)
                    .font(.system(size: 10))
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 5).fill(Color.orange.opacity(0.12)))
            }
        }
        .padding(10)
    }

    @ViewBuilder
    private var galleryScrollList: some View {
        if let project = state.activeProject, (!project.shots.isEmpty || !project.composites.isEmpty) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    if !project.composites.isEmpty {
                        Text("步骤拼图 (\(project.composites.count))")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.purple)
                            .padding(.horizontal, 4)
                            .padding(.top, 2)

                        ForEach(Array(project.composites.enumerated()), id: \.element.id) { idx, comp in
                            compositeCard(comp: comp, index: idx)
                        }

                        if !project.shots.isEmpty {
                            Divider().padding(.vertical, 4)
                            Text("单张截图 (\(project.shots.count))")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 4)
                        }
                    }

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
                Text("按 ⌥⌘S 抓取窗口，或拖入/导入本地图片")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    .multilineTextAlignment(.center)
                Button {
                    state.importImagesWithPanel()
                } label: {
                    Label("导入本地图片", systemImage: "photo.badge.plus")
                        .font(.system(size: 11, weight: .medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                Spacer()
            }
            .padding(16)
        }
    }

    private func compositeCard(comp: CompositeShot, index: Int) -> some View {
        let isSelected = state.selectedCompositeID == comp.id
        return VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .topLeading) {
                if let thumb = state.compositeThumbnailCache[comp.id] {
                    Image(nsImage: thumb)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: .infinity, minHeight: 68, maxHeight: 96)
                        .background(Color.black.opacity(0.15))
                        .clipShape(RoundedRectangle(cornerRadius: 5))
                } else {
                    RoundedRectangle(cornerRadius: 5)
                        .fill(Color.purple.opacity(0.1))
                        .frame(height: 70)
                        .overlay(Image(systemName: "rectangle.3.group").foregroundStyle(.purple))
                }

                Text("拼图 · \(comp.style.layout.shortLabel)")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.purple))
                    .padding(5)
            }

            HStack(spacing: 4) {
                if state.renamingCompositeID == comp.id {
                    TextField("拼图标题", text: $state.renameCompositeDraft)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11))
                        .onSubmit {
                            state.renameComposite(id: comp.id, newTitle: state.renameCompositeDraft)
                            state.renamingCompositeID = nil
                        }
                } else {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(comp.title)
                            .font(.system(size: 11, weight: .medium))
                            .lineLimit(1)
                        Text("\(comp.tiles.count) 张联动 · \(comp.style.layout.displayName)")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 2)
                if isSelected {
                    Menu {
                        Button("重命名") {
                            state.renameCompositeDraft = comp.title
                            state.renamingCompositeID = comp.id
                        }
                        Button("复制 PNG") {
                            state.copyCompositeToClipboard(comp)
                        }
                        Button("导出此拼图...") {
                            state.exportCompositeWithPanel(comp)
                        }
                        Divider()
                        Button("删除步骤拼图", role: .destructive) {
                            state.deleteComposite(id: comp.id)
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
                .fill(isSelected ? Color.purple.opacity(0.16) : Color.purple.opacity(0.04))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(isSelected ? Color.purple : Color.purple.opacity(0.22), lineWidth: isSelected ? 1.5 : 1)
                )
        )
        .contentShape(Rectangle())
        .onTapGesture {
            state.selectComposite(comp.id)
        }
    }

    private func shotCard(shot: Shot, index: Int, total: Int) -> some View {
        let isSelected = !state.isMultiSelectMode && state.selectedShotID == shot.id
        let multiOrder = state.multiSelectedShotIDs.firstIndex(of: shot.id)
        let isChecked = multiOrder != nil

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

                HStack {
                    if state.isMultiSelectMode {
                        ZStack {
                            Circle()
                                .fill(isChecked ? Color.purple : Color.black.opacity(0.55))
                                .frame(width: 20, height: 20)
                                .overlay(Circle().stroke(Color.white, lineWidth: 1.5))
                            if let order = multiOrder {
                                Text("\(order + 1)")
                                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                                    .foregroundStyle(.white)
                            }
                        }
                    } else {
                        Text(String(format: "%02d", index + 1))
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(isSelected ? Color.accentColor : Color.black.opacity(0.68)))
                    }

                    Spacer()

                    if shot.cropRect != nil {
                        Text("已裁切")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color.orange.opacity(0.85)))
                    }
                }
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
                        if shot.cropRect != nil {
                            Button("锁定此裁切区用于连拍") {
                                state.lockCurrentShotCropAsTemplate()
                            }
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
                .fill(isChecked ? Color.purple.opacity(0.14) : (isSelected ? Color.accentColor.opacity(0.14) : Color.primary.opacity(0.03)))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(
                            isChecked ? Color.purple : (isSelected ? Color.accentColor : Color.primary.opacity(0.08)),
                            lineWidth: (isChecked || isSelected) ? 1.5 : 1
                        )
                )
        )
        .contentShape(Rectangle())
        .onTapGesture {
            if state.isMultiSelectMode {
                state.toggleMultiSelectShot(shot.id)
            } else {
                state.selectShot(shot.id)
            }
        }
    }

    private var footerActions: some View {
        VStack(spacing: 6) {
            if state.isMultiSelectMode {
                Button {
                    state.createCompositeFromMultiSelected()
                } label: {
                    Label("合并为步骤拼图 (\(state.multiSelectedShotIDs.count)张)", systemImage: "rectangle.3.group.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.purple)
                .controlSize(.regular)
                .disabled(state.multiSelectedShotIDs.count < 2)

                Button {
                    state.applyCurrentCropToMultiSelectedShots()
                } label: {
                    Label("统一套用当前裁切框", systemImage: "crop")
                        .font(.system(size: 11))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(state.multiSelectedShotIDs.isEmpty)
            } else {
                if !(state.activeProject?.composites.isEmpty ?? true) {
                    Toggle("批量导出含步骤拼图", isOn: $state.includeCompositesInBatchExport)
                        .font(.system(size: 10))
                        .toggleStyle(.checkbox)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                Button {
                    state.batchExportProjectWithPanel()
                } label: {
                    Label("批量导出本教程", systemImage: "square.and.arrow.up.on.square")
                        .font(.system(size: 12, weight: .medium))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
                .disabled((state.activeProject?.shots.isEmpty ?? true) && (state.activeProject?.composites.isEmpty ?? true))
            }
        }
        .padding(10)
    }

    private func commitNewProject() {
        state.createProject(name: state.newProjectNameDraft)
        state.showingNewProjectSheet = false
    }
}
