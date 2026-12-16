<div align="center">

# TutorShot

**CLI-First macOS 教程配图自动化与非破坏性标注工坊**

*Automated, fixed-ratio, shadow-free macOS tutorial screenshots, AX-precision callouts, multi-step composites, and a built-in zero-dependency web canvas — engineered for both humans and AI agents.*

[![Release](https://img.shields.io/badge/release-v1.0-111827?style=flat-square)](https://github.com/zhm20001/TutorShot/releases/tag/v1.0)
[![Platform](https://img.shields.io/badge/macOS-14%2B-0f172a?style=flat-square&logo=apple)](https://github.com/zhm20001/TutorShot)
[![Swift](https://img.shields.io/badge/Swift-6.0-F05138?style=flat-square&logo=swift&logoColor=white)](https://swift.org)
[![Dependencies](https://img.shields.io/badge/external%20deps-0-16a34a?style=flat-square)](#架构设计)
[![License](https://img.shields.io/badge/license-MIT-2563eb?style=flat-square)](LICENSE)

</div>

---

## 为什么做 TutorShot？

写软件教程或公众号技术长文时，传统截图工具总有 4 个绕不开的痛点：

| 常见痛点 | TutorShot 的解法 |
| :--- | :--- |
| **窗口大小忽大忽小**，整篇文章配图比例混乱，手机端字如蚂蚁 | 按预设一键规范目标窗口比例/尺寸（如 **`1440×1080` 4:3**），小屏 2× Retina 自动 4:3 等比收缩，用完一条命令 `--restore` 还原 |
| **macOS 原生截图带大片黑影和透明圆角**，贴进白底文章边界发脏 | 基于 `ScreenCaptureKit` 无阴影隔离单窗口抓取，四角自动不透明填实，配像素级锐利 `0px / 1px / 2px` 外框 |
| **红框、箭头、光标靠手描易歪且不可逆**，改一个位置得重截 | 支持 macOS Accessibility (`AXUIElement`) **精准读取按钮归一化坐标**（兼容 Electron/Chromium），全流程非破坏性矢量叠加 |
| **自编译 `.app` 每次更新签名变化导致录屏/辅助功能权限失效** | **CLI-First 无头直连架构**：`tutorshot` 直接进程内直调核心库，不启动 `.app`、不弹 Dock，权限直接继承宿主终端，重编 100 次不掉权 |

---

## 架构设计

**零第三方依赖**（纯 Swift 6 + 原生 `ScreenCaptureKit` / `CoreGraphics` / `CoreImage` / `ApplicationServices`），三种形态共享同一份 `TutorShotCore` 渲染引擎与本地数据目录 `~/Library/Application Support/TutorShot/`：

```mermaid
flowchart LR
    Agent["AI Agent / 终端用户"] --> CLI["tutorshot CLI<br/>无头直连 · JSON 输出"]
    Browser["本地浏览器"] --> Web["tutorshot edit<br/>纯 Swift HTTP + 内嵌 Canvas"]
    Human["macOS 桌面用户"] --> App["TutorShot.app（可选）<br/>SwiftUI 离线工作台 · ⌘R 热刷新"]

    CLI --> Core["TutorShotCore<br/>ScreenCaptureKit · AXUIElement · RenderEngine · CompositeRenderEngine"]
    Web --> Core
    App --> Core

    Core <--> Store["~/Library/Application Support/TutorShot/<br/>presets.json · cli-state.json · projects/*/project.json & raw/*.png"]
```

---

## 30 秒快速上手

### 环境要求
- macOS 14.0 (Sonoma) 或更高版本
- Swift 6 工具链（安装 Xcode Command Line Tools：`xcode-select --install` 即可，无需完整 Xcode）

### 一键编译安装独立 CLI

```bash
git clone https://github.com/zhm20001/TutorShot.git
cd TutorShot
./scripts/install-cli.sh
```

脚本会编译 release 独立二进制并自动安装到 `/opt/homebrew/bin/tutorshot`（Intel Mac 自动回退 `/usr/local/bin` 或 `~/.local/bin`），同时创建 `tutorshot-cli` 兼容软链。

### 验证运行与权限

```bash
tutorshot ping
```

返回 `mode: "standalone"` 即表示无头直连模式已就绪：
- 若 `screenRecordingGranted` 或 `accessibilityGranted` 为 `false`，请在「**系统设置 → 隐私与安全性**」中为你的**当前宿主应用**（如 Terminal / iTerm2 / Ghostty / Orca / Cursor）开启对应权限。
- 权限归属宿主应用后，后续拉代码、改代码、重跑 `./scripts/install-cli.sh` **永不再触发权限失效**。

---

## 核心特性

### 1. 官方内置预设（含「微信公众号 4:3」标准预设）
开箱自带 5 套官方预设（升级自动按固定 UUID 增量合并，不覆盖你的个性化修改），支持中文名、英文别名或 UUID 一键切换：

| 预设名称 | 窗口规格 | 外框 / 光标 | 导出策略 | 快捷别名 |
| :--- | :--- | :--- | :--- | :--- |
| **微信公众号 4:3 · 1440×1080 · 1px 细框** | `1440×1080`（小屏自动 4:3 等比收缩） | `1px` 细灰框 · 红圈圆心光标 | 无损 PNG · **`maxWidth(1440)`**（仅缩小不放大） | `公众号` / `微信` / `wechat` / `weixin` / `mp` |
| **教程标准 4:3 · 1px 细框 · 带圆心光标** | `4:3` | `1px` 细灰框 · 红圈圆心光标 | 无损 PNG · 原始分辨率 | `教程标准` |
| **宽屏演示 16:9 · 2px 灰框 · 带圆心光标** | `16:9` | `2px` 灰框 · 红圈圆心光标 | 无损 PNG · 统一宽 `1600px` | `16:9` |
| **深色文章 4:3 · 2px 暗边 · 隐藏鼠标** | `4:3` | `2px` 暗边 · 隐藏光标 | 无损 PNG · 原始分辨率 | `深色` |
| **紧贴无边距 4:3 · 0px 零外框** | `4:3` | `0px` 无框 · 红圈圆心光标 | 无损 PNG · 原始分辨率 | `无边距` |

> **`maxWidth(1440)` 语义**：2× Retina 整窗截图（如 `2400×1800`）自动等比下采样到 `1440×1080` 避免平台二次暴压；1× 屏或局部裁剪特写（如 `960×600`）保持原生像素绝不强行放大拉糊。

### 2. AX 控件坐标探测 + 非破坏性矢量标注
- `tutorshot inspect-ui --app <App> --query "<文案>"` 自动开启 Chromium/Electron 的 `AXManualAccessibility` 并深度遍历 DOM/AX 树，返回按钮精确归一化矩形 `normalizedRect` 与中心点 `center`。
- `--app` 同时支持匹配应用名、窗口标题与 `bundleIdentifier`（如 `--app codex` 直接命中 `com.openai.codex`）。
- 抓拍瞬间光标位于窗口外且未手动移动时，自动跳过渲染，避免边缘压出半截光标。
- 支持 **红框（`rectangle`）**、**椭圆（`ellipse`）**、**指示箭头（`arrow`）**、**自动递增步骤序号（`stepBadge`）**、**隐私打码（高斯模糊 / 像素马赛克 `blur`）**、**5 种自定义矢量光标**与**非破坏性裁剪（`crop`）**。

### 3. 13 种布局多图步骤拼接（`stitch`）
把连续 2~6 步微操作合并成一张节奏清晰的教学步骤图，修改源单图红框或裁切会自动同步回拼图：
- **13 种排版**：横向 `horizontal2 / 3 / 4 / Auto`、宫格 `grid2x2 / 3x2 / 2x3`、纵向 `vertical2 / 3 / Auto`、主从聚焦 `heroLeft2Right / heroTop2Bottom / heroTop3Bottom`。
- **3 种对齐策略**：`preserveUIScale`（保持 UI 字号一致）、`equalEdgeFit`（等高/等宽严格贴合）、`uniformGridContain`（严格等大宫格）。
- 省略 `--fixed-width` 时自动沿用当前激活预设的目标宽度（公众号预设自动输出 `1440px` 宽，与单图视觉完全一致）。

### 4. 内置零依赖本地网页微调画布（`tutorshot edit`）
AI 批量抓图和初步画红框之后，随时用一条命令启动本地可视化微调画布：

```bash
tutorshot edit                              # 自动在 127.0.0.1 启动并打开浏览器
tutorshot edit --project "教程名" --port 48120 --no-open
```

- **零 Node/npm 依赖**：纯 Swift Loopback HTTP 服务 + 内嵌单文件自包含 HTML/Canvas 编辑器。
- **支持本地图片导入**：点击左侧「＋ 导入本地图片」或直接拖入一张/多张 PNG、JPEG、HEIC、WebP、TIFF 等图片即可进入完整非破坏性编辑（自动纠偏 EXIF 方向）。
- **完整可视微调**：鼠标拖拽/缩放/增删红框、椭圆、箭头、步骤圆标、打码、光标，拖拽裁剪框并一键锁定公众号常用比例（`自由` / `4:3` / `16:10` / `2:1`）及实时画幅护栏提示。
- **像素级真图预览与导出**：直接调用后端 `TutorShotCore.RenderEngine` 实时渲染与导出，保证浏览器里看到的与 CLI 导出像素级一致；终端按 `Ctrl+C` 优雅退出。

### 5. 可选原生 SwiftUI 离线工作台（`TutorShot.app`）
如果你偏好原生 macOS 桌面应用（含右侧迷你抓拍小窗与全局快捷键），可随时打包运行：

```bash
./scripts/build-app.sh
open dist/TutorShot.app
```

`TutorShot.app` 与 CLI 读写同一份本地目录，支持**本地图片多选/拖拽导入（`⌘I`）**、**窗口回前台自动热刷新**与 **`⌘R` 手动刷新磁盘**；仅做离线编辑、微调标注与批量导出时完全不需要任何系统权限。

---

## CLI 完整工作流示例

```bash
# 1. 新建教程项目并套用「微信公众号 4:3 · 1440×1080」官方预设
tutorshot select-project --name "软件快速入门"
tutorshot select-preset --preset "公众号"

# 2. 查看当前窗口，省略尺寸参数即按当前预设 1440×1080 调整目标窗口
tutorshot windows
tutorshot resize --app Orca

# 3. 精准获取按钮 AX 坐标并抓拍无阴影原图（截下拉菜单/Hover 加 --popups）
tutorshot inspect-ui --app Orca --query "设置"
tutorshot capture --app Orca --title "打开设置面板"

# 4. 非破坏性加红框（外扩 6pt 不压字）、圆心光标与隐私打码
tutorshot annotate \
  --rect 0.12,0.18,0.14,0.04 --rect-padding 6 \
  --cursor-pos 0.19,0.20 --cursor-visible true --cursor-shape targetCircle \
  --blur 0.72,0.02,0.24,0.04

# 5. 将连续步骤合并为左右/三连/2×2 拼图（自动沿用 1440px 输出宽）
tutorshot stitch \
  --layout horizontal2 --alignment equalEdgeFit \
  --captions "步骤一：打开菜单|步骤二：确认配置"

# 6. 批量导出无损 PNG 并返回 JSON 清单
tutorshot export --out ./images

# 7. （可选）打开浏览器可视化微调，或跨命令还原目标应用原窗口尺寸
tutorshot edit --project "软件快速入门"
tutorshot resize --app Orca --restore
```

### 命令速查

| 命令 | 说明 |
| :--- | :--- |
| `tutorshot ping` | 检查运行模式（`standalone`/`ipc`）、当前项目/预设与系统权限状态 |
| `tutorshot windows` | 列出当前可见可抓取的应用窗口（含 `windowID`、`appName`、`bundleIdentifier`、`frame`） |
| `tutorshot presets` | 列出所有风格预设及窗口/导出规格、快捷别名 |
| `tutorshot projects` | 列出全部教程项目，以及当前项目内的所有截图与拼图 |
| `tutorshot select-project --name <名>` | 切换或新建教程项目（加 `--no-create` 仅切换不新建） |
| `tutorshot select-preset --preset <名/别名/UUID>` | 切换风格预设（如 `公众号`、`wechat`、`16:9`） |
| `tutorshot resize [--app <名> \| --window-id <id>]` | 按当前预设调整窗口尺寸，支持 `--ratio 4:3`、`--width W --height H`、`--restore` |
| `tutorshot inspect-ui [--app <名>] [--query <词>]` | 读取窗口内控件精准归一化坐标与中心点 |
| `tutorshot capture [--app <名>] [--title <名>]` | 无阴影抓取单窗口原图，支持 `--popups`、`--crop x,y,w,h`、`--delay-ms N` |
| `tutorshot annotate [--shot <uuid>] ...` | 非破坏性添加/替换红框、椭圆、箭头、序号、打码、裁剪、光标与边框样式 |
| `tutorshot stitch [--shots id1,id2,...] ...` | 创建非破坏性多图步骤拼图（13 种布局、3 种对齐、流程箭头与图注） |
| `tutorshot export --out <目录>` | 渲染并导出单图、单拼图或整项目全部图片，返回 JSON 清单 |
| `tutorshot edit [--project <名>] [--port <端口>]` | 启动内置零依赖本地网页微调画布（加 `--no-open` 仅打印 URL） |
| `tutorshot raw [--json '<JSON>']` | 直接发送原始 `AutomationRequest` JSON（支持 stdin） |

> 运行 `tutorshot --help` 查看全部参数细节；显式传入 `--via-app` 或 `--socket <path>` 可兼容旧版 Unix Socket IPC 模式。

---

## 接入 AI Agent Skill

仓库内置面向 AI Coding Agent 的完整操作指南 [skills/tutorshot/SKILL.md](skills/tutorshot/SKILL.md)（包含无头执行流程、微信公众号 3 档画幅护栏、AX 精准标注规范与视觉自检门禁）。

安装到本机通用 Agent Skill 目录（支持 Claude Code / Codex / Cursor / Orca / Antigravity 等）：

```bash
mkdir -p ~/.agents/skills/tutorshot
cp skills/tutorshot/SKILL.md ~/.agents/skills/tutorshot/SKILL.md
```

之后在任意对话中直接告诉 AI：

> 「用 `tutorshot` 帮我给 XX 软件写一篇微信公众号图文教程，自动调好 4:3 比例、抓图、标红框并导出到 `./images`。」

AI 即可自动完成从调窗、抓图、AX 精准标注、拼图到导出和图文合稿的全流程。

---

## 项目结构与开发测试

```text
TutorShot/
├── Package.swift                             # Swift 6 Package（零第三方依赖）
├── Sources/
│   ├── TutorShotCore/                        # 核心纯库（可独立单测）
│   │   ├── Automation/                       # 无头引擎与共享操作（HeadlessAutomationEngine / AutomationOperations）
│   │   ├── Geometry/                         # 坐标系转换、窗口比例求解与命中检测
│   │   ├── IPC/                              # 协议 DTO 与 Unix Socket 传输（兼容模式）
│   │   ├── Models/                           # 预设、截图、标注与多图拼图数据模型
│   │   ├── Persistence/                      # presets.json / cli-state.json / project.json 持久化
│   │   ├── Rendering/                        # CoreGraphics + CoreImage 单图与拼图渲染引擎
│   │   ├── System/                           # ScreenCaptureKit 抓拍、AXUIElement 探测、窗口管理
│   │   └── WebEditor/                        # 纯 Swift Loopback HTTP 服务与内嵌 Canvas 编辑器
│   ├── TutorShotCLI/                         # `tutorshot` 独立无头命令行入口
│   └── TutorShotApp/                         # 可选原生 SwiftUI 工作台与迷你抓拍小窗
├── Tests/TutorShotCoreTests/                 # 36 项端到端与核心单元测试
├── scripts/
│   ├── install-cli.sh                        # 一键编译安装独立无头 `tutorshot`
│   ├── build-app.sh                          # 打包可选 `TutorShot.app`（支持自定义 SIGN_IDENTITY）
│   └── generate_icon.swift                   # 程序化生成 macOS 应用图标
├── skills/tutorshot/SKILL.md                 # AI Agent 标准化工作流 Skill
└── docs/specs/                               # 架构与功能设计文档
```

### 运行测试与本地构建

```bash
# 运行全部核心与自动化单元测试（36 项）
swift run TutorShotCoreTests

# 重新编译并覆盖安装无头 CLI
./scripts/install-cli.sh

# （可选）打包原生 .app（支持传 SIGN_IDENTITY="Developer ID Application: ..."）
./scripts/build-app.sh
```

### 桌面端快捷键一览（使用 `TutorShot.app` 时）

| 快捷键 | 功能 |
| :--- | :--- |
| `⌥⌘S` / `⌥⌘D` | 全局立即截取 / 延时倒计时截取目标窗口 |
| `⌥⌘R` | 全局按当前预设调整目标窗口比例 |
| `⌘I` | 导入本地图片到当前教程（支持多选，亦可直接拖入窗口） |
| `⌘R` | 从磁盘热刷新 CLI 新增的截图、标注与预设 |
| `⌘1` / `⌘2` / `⇧⌘M` | 切换完整工作台 / 右侧迷你抓拍小窗 / 缩到菜单栏 |
| `⌘C` / `⌘Z` / `⇧⌘Z` | 复制最终渲染 PNG 到剪贴板 / 撤销 / 重做 |
| `V / C / R / O / A / N / B / M` | 切换选择 / 裁剪 / 红框 / 椭圆 / 箭头 / 序号 / 打码 / 光标工具 |

---

## License

Released under the [MIT License](LICENSE).
