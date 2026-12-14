# TutorShot — macOS 教程配图固定风格截图与标注工坊

一款专为 macOS 教程写作打造的原生轻量级截图与标注软件（Swift 6 + SwiftUI / AppKit + ScreenCaptureKit + CoreGraphics/CoreImage）。

## 核心功能

- **窗口比例规范化与一键还原**：选中目标应用窗口（如 Orca），按预设比例（`4:3`、`16:9`、`16:10`、`1:1`、自定义比例或固定尺寸）自动缩放定位，并支持一键还原窗口原始尺寸。
- **无阴影隔离单窗口抓取**：基于 `ScreenCaptureKit` 仅截取目标应用窗口本体，彻底消除 macOS 原生截图自带的大片阴影与透明占位；可选勾选「包含应用弹出菜单 / Hover 浮层」。
- **自定义外围像素圈（零透明）**：精确设置 `0px / 1px / 2px / N px` 像素级锐利外框、额外纯色留边与外框/底色；默认自动填补 macOS 窗口四角圆角的透明像素，输出 100% 不透明矩形，贴进文章边界干净利落。
- **自定义光标样式（支持带圆心的圆形）**：抓拍瞬间隐去系统箭头并精确记录光标相对坐标，截后可非破坏性切换显隐、切换形状（**带圆心的圆形**、空心圆环、实心圆点、高亮光晕圆、简洁矢量箭头）、调整大小/颜色，或直接在画布上拖动微调落点。
- **非破坏性裁切、裁切框锁定连拍与教程标注**：支持区域裁切（自由或锁定 `4:3 / 16:9 / 1:1`）、**一键复用上一张裁切框**、**锁定裁切区连续抓拍**与多图批量统一裁切；内置红框、红圈（按住 `Shift` 画正圆/正方形）、指示箭头（`Shift` 45° 对齐）、自动递增步骤序号（`① ② ③`）与隐私打码（高斯模糊 / 像素马赛克），支持多步撤销/重做（`⌘Z / ⇧⌘Z`）。
- **多图步骤拼接（非破坏性实时联动）**：在左侧图集多选 2~6 张截图（或一键「拼最近3张」）即可合并为步骤拼图，原单图继续保留且修改红框/光标/裁切会自动同步回拼图。内置 **13 种排版预设**（横向 `1×2 / 1×3 / 1×4 / 1×N`、宫格 `2×2 / 3×2 / 2×3`、纵向 `2×1 / 3×1 / N×1`、主从聚焦 `左1右2 / 上1下2 / 上1下3`）、**3 种尺寸对齐模式**（保持 UI 字号一致 / 等高对齐 / 严格等大宫格）、流程箭头（`→ / ↓`）、步骤角标（`① ② ③` / `Step 1`）、底部单行图注与双层锐利像素边框。
- **固定风格预设与教程图集管理**：同一教程的截图自动按步骤归档，支持「一键同步当前风格到本教程全部截图」、一键复制 PNG 到剪贴板（`⌘C`），以及按 `step-{nn}` 模板统一宽度/倍率批量导出。
- **三种贴合写作节奏的窗口形态**：
  - **右侧迷你抓拍小窗（`⌘2`）**：自动停靠在屏幕右侧、可选置顶；调整目标应用为 4:3 时会自动避开右侧小窗，左操作右点按钮完全不重叠。
  - **完整编辑工作台（`⌘1`）**：左侧图集 + 中间所见即所得矢量画布 + 右侧风格与属性检查器。
  - **缩到菜单栏（`⇧⌘M`）**：主动隐藏窗口由右上角菜单栏接管；**直接点击窗口关闭按钮（`×`）或 `⌘Q` 会彻底退出软件，绝不赖在菜单栏里。**

## 快捷键一览

| 快捷键 | 功能 |
| --- | --- |
| `⌥⌘S` | 全局立即截取目标窗口 |
| `⌥⌘D` | 全局延时倒计时截取（不抢焦点，方便截 Hover/下拉菜单） |
| `⌥⌘R` | 全局将目标窗口调整为预设比例 |
| `⌘1` / `⌘2` | 切换「完整编辑工作台」/「右侧迷你抓拍小窗」 |
| `⇧⌘M` | 主动缩到右上角菜单栏 |
| `⌘C` | 复制最终渲染图片 (PNG) 到剪贴板 |
| `⌘R` | 从磁盘热刷新 CLI 新增的截图、标注与预设 |
| `⌘Z` / `⇧⌘Z` | 撤销 / 重做 |
| `V / C / R / O / A / N / B / M` | 切换工具（选择 / 裁切 / 红框 / 红圈 / 箭头 / 序号 / 打码 / 光标） |
| `Delete` | 删除当前选中的标注 |
| `⌘Q` 或关闭主窗 | 彻底退出 TutorShot |

## 构建与安装（推荐：无头直连 CLI-First 模式）

```bash
# 运行核心单元测试
swift run TutorShotCoreTests

# 一键编译并安装独立无头 CLI 到 /opt/homebrew/bin/tutorshot（同时软链 tutorshot-cli）
./scripts/install-cli.sh
```

> **为什么推荐无头 CLI？**
> `tutorshot` 默认直接进程内调用 `TutorShotCore`，**不依赖 `TutorShot.app`、不弹 Dock 图标、不折腾 ad-hoc 签名**。录屏与辅助功能权限直接归属你的宿主应用（Orca / Terminal / iTerm2），重编更新 CLI 100 次都无需重新授权。

如需使用原生 SwiftUI 离线画布（支持 `⌘R` / 回前台自动从磁盘热刷新 CLI 新增的截图与预设，纯编辑导出无需系统权限）：

```bash
./scripts/build-app.sh
open dist/TutorShot.app
```

## AI 自动化与本地网页微调画布（CLI + `tutorshot edit` + Skill）

```bash
# 1. 检查无头模式状态与宿主权限
tutorshot ping

# 2. 建项目 + 一键套用官方「微信公众号 4:3 · 1440×1080 · 1px 细框」预设
tutorshot select-project --name "Orca 快速入门"
tutorshot select-preset --preset "公众号"   # 支持别名：微信 / wechat / weixin / mp

# 3. 调整窗口（省略尺寸参数即按当前预设 1440×1080 执行，小屏自动 4:3 等比收缩）
tutorshot resize --app Orca
tutorshot inspect-ui --app Orca --query "设置"

# 4. 抓图、精准画红框与带圆心光标、拼图（自动沿用 1440px 宽）、导出清单
tutorshot capture --app Orca --title "步骤 1"
tutorshot annotate --rect 0.1,0.2,0.15,0.05 --rect-padding 6 --cursor-pos 0.175,0.225
tutorshot stitch --layout horizontal3 --captions "打开菜单|开启开关|保存"
tutorshot export --out ./tutorial-images

# 5. 打开内置零依赖本地网页微调画布（直接读写 project.json，后端 RenderEngine 像素级预览与导出）
tutorshot edit --project "Orca 快速入门"          # 默认自动打开浏览器，Ctrl+C 优雅退出
tutorshot edit --port 48120 --no-open             # 指定端口且仅输出 URL

# 6. 跨命令还原目标应用窗口原始尺寸
tutorshot resize --app Orca --restore
```

> 如需兼容旧版 Unix Socket IPC 模式，可显式传 `--via-app` 或 `--socket /tmp/tutorshot-<uid>.sock`。

配套 Agent Skill 位于 `skills/tutorshot/SKILL.md`（并已同步安装到 `~/.agents/skills/tutorshot/SKILL.md`），在单次对话中直接让 AI「用 TutorShot 帮我写一篇 XX 教程」即可自动完成全流程。

