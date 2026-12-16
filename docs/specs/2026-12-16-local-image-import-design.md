# TutorShot 本地图片导入设计说明

**日期**：2026-12-16  
**范围**：`TutorShotCore` 共享导入模块 + `TutorShot.app`（原生 macOS 工作台）+ `tutorshot edit`（内置本地网页画布）  
**交互方式**：文件多选导入 + 拖拽图片进窗口/画布

---

## 1. 目标与原则

- 允许用户将任意本地图片（PNG / JPEG / HEIC / WebP / TIFF / BMP / GIF）直接导入当前教程项目，无缝进入现有非破坏性编辑工作流（裁剪、红框/椭圆/箭头/序号/打码、光标、外框样式、步骤拼图、单图与批量导出、App↔Web 磁盘同步）。
- 零第三方依赖，复用 macOS 原生 `ImageIO` / `CoreImage` 与现有 `WorkspaceStore`。
- App 端与 Web 端共享同一份解码、EXIF 方向纠偏、DPI 推导与 `Shot` 构建逻辑，确保行为完全一致。

## 2. 核心层设计（`TutorShotCore`）

新增 `Sources/TutorShotCore/Persistence/ImageImporter.swift`：

- **解码与安全校验**：
  - `ImageImporter.decode(data:filename:)` / `ImageImporter.decode(fileURL:)` 使用 `CGImageSource` 解码。
  - 读取 `kCGImagePropertyOrientation`（兜底 TIFF orientation），对 `2...8` 的旋转图片通过 `CIImage.oriented(forExifOrientation:)` 纠偏为正向 `CGImage`；正向图片零重绘直接透传。
  - 单边像素上限 `16384 px`，拒绝空文件、损坏或非图片字节流，输出清晰中文 `LocalizedError`。
- **`backingScale` 推导**：
  - 有 DPI 元数据时：`dpi >= 130` 映射为 `min(3.0, round(dpi / 72.0))`（如 macOS Retina 截图 144 DPI → `2.0`），否则 `1.0`。
  - 无 DPI 元数据时：`pixelWidth >= 2000` 视为 `2.0`，否则 `1.0`。
- **`Shot` 元数据默认值**：
  - `title`：文件名去扩展名；无文件名时回退为 `导入图片 NN`。
  - `sourceAppName`：`"本地导入"`；`sourceWindowTitle`：原始文件名。
  - `capturedCursor`：`nil`（默认不渲染假光标；用户使用光标工具 `M` 点击后按现有逻辑正常显示）。
  - `cropRect`：`nil`（不继承项目的连拍 `lockedCropRect`）。
  - 通过 `WorkspaceStore.saveRawImage` 统一落盘为 `raw/<shotID>.png`。

## 3. 网页画布（`tutorshot edit`）

- **HTTP 接口（`LocalWebEditorServer.swift`）**：
  - 新增 `POST /api/projects/<projectID>/shots/import?filename=<encoded>`：直接接收图片原始二进制请求体（避免 Base64 膨胀和 multipart 解析复杂度），成功返回 `{ ok: true, shot, updatedAt }`，解码失败返回 `400`，项目不存在返回 `404`。
  - `LocalHTTPServer` 请求体上限由 `16 MB` 提升至 `64 MB`，超限时直接返回 `413 Payload Too Large` JSON 错误，读取缓冲块提升至 `64 KB`。
- **前端界面（`WebEditorHTML.swift`）**：
  - 左侧图集顶部新增「＋ 导入本地图片」按钮（隐藏 `<input type="file" accept="image/*" multiple>`）。
  - 空项目画布占位页新增「导入本地图片」主按钮及拖拽提示。
  - 全局 `dragenter` / `dragover` / `dragleave` / `drop` 拖拽蒙层：拖入单张或多张本地图片时高亮提示，松手后按顺序逐张上传并显示进度（`正在导入 i/N`），跳过失败文件并汇总 Toast 提示，完成后自动刷新侧栏并选中最新导入图片。

## 4. 原生桌面端（`TutorShot.app`）

- **`AppState`**：
  - 新增 `isImageDropTargeted: Bool`、`importImagesWithPanel()`（`NSOpenPanel` 多选图片）与 `importImages(from urls: [URL]) -> [Shot]`（安全作用域访问、逐文件容错跳过、写入缓存与缩略图、选中最后导入图、汇总状态提示）。
- **界面入口**：
  - `StudioWorkbenchView`：顶部工具栏新增「导入图片」按钮；空画布占位页新增「导入本地图片」按钮；整个工作台绑定 `.onDrop(of: [.fileURL])` 与半透明蓝色高亮拖拽蒙层。
  - `ShotGallerySidebar`：空列表提示同步说明支持按钮导入或拖拽导入，顶部图集区提供快捷导入入口。
  - `TutorShotMain`：菜单栏「抓拍」菜单新增「导入本地图片…（`⌘I`）」。

## 5. 验证计划

- `ImageImportTests`：覆盖 PNG/JPEG 解码、EXIF 旋转纠偏、DPI/分辨率 `backingScale` 推导、中英文文件名标题提取、不继承 `lockedCropRect`、空/损坏/超限错误处理，以及 `RenderEngine` 渲染导入图（默认无光标与手动加标注）。
- `AutomationTests`：覆盖 `WebEditorAPIHandler` 与真实 TCP `LocalHTTPServer` 的 `POST /api/projects/<pid>/shots/import` 端到端上传（含中文文件名 Query、解码报错 400、超限 413、导入后可直接渲染预览）。
- 全量运行 `swift run TutorShotCoreTests`、`swift build`、`./scripts/install-cli.sh` 与 `./scripts/build-app.sh`。
