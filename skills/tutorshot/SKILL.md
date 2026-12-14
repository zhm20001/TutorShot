---
name: tutorshot
description: Automate styled macOS tutorial screenshots, precision UI annotations, multi-step composite strips, and illustrated Markdown guides via the standalone headless tutorshot CLI (and built-in local web canvas `tutorshot edit`). Use when authoring an app tutorial, capturing fixed-ratio (e.g. 4:3) shadow-free window shots, highlighting buttons with red boxes or target-circle cursors, or stitching consecutive step images.
---

# TutorShot — Automated Tutorial Capture & Annotation

Run the standalone headless `tutorshot` CLI directly in-process over `TutorShotCore` — **no `TutorShot.app` launch, no Dock icon, no Unix socket required**. Every command outputs structured JSON on `stdout` and persists shots, annotations, and composites non-destructively in `~/Library/Application Support/TutorShot/` (shared with both the built-in `tutorshot edit` local web canvas and the optional `TutorShot.app` offline canvas).

Because `tutorshot` runs headless in-process, macOS Screen Recording and Accessibility TCC permissions are inherited directly from the host app (e.g. Orca / Terminal / iTerm2) — rebuilding `tutorshot` never invalidates permissions.

## Binary Discovery

Locate `tutorshot` in this order (set `CLI=...` for the rest of the run):
1. `/opt/homebrew/bin/tutorshot` (default install path from `./scripts/install-cli.sh`)
2. `which tutorshot` or `which tutorshot-cli`
3. `/Applications/TutorShot.app/Contents/MacOS/tutorshot` (or `tutorshot-cli`)
4. Run `$CLI --help` whenever you need exact flag syntax or enum names. (Pass `--via-app` only if you explicitly want to route over legacy Unix-socket IPC to a running `TutorShot.app`.)

## WeChat Official Account Tutorial Standard (微信公众号教程标准工作流)

When producing tutorial screenshots for **微信公众号 / WeChat Official Account articles**, always activate the official built-in WeChat preset first (`微信公众号 4:3 · 1440×1080 · 1px 细框`, lossless PNG, `maxWidth(1440)` downsample-only cap, `1px` gray border, `targetCircle` cursor):

```bash
$CLI select-project --name "<tutorial-title>"
$CLI select-preset --preset "公众号"    # aliases: 微信 / wechat / weixin / mp
$CLI resize --app "<App>"              # omits size flags -> applies preset 1440×1080 (4:3, auto-shrinks proportionally on smaller 2× screens)
```

- **1× non-Retina displays (e.g. `3440×1440`)**: keep the target window at `1440×1080` and zoom the app/browser content in with `Cmd +` to **`115% ~ 125%`** so text stays sharp and legible on mobile.
- **2× Retina displays (e.g. 14" MacBook)**: `resize --app "<App>"` automatically shrinks `1440×1080` proportionally in `4:3` to fit the visible screen, and `maxWidth(1440)` downsamples full-window exports to `1440px` wide without upscaling smaller crops.
- **Aspect-ratio guardrail (全篇画幅护栏)**: keep **every** exported image (full window, web page, zoomed detail, or composite) strictly within **`4:3 (1.33:1) ~ 2:1`** and **`1080px ~ 1440px`** wide (local crops minimum **`≥ 900px`** wide):
  - **Never** export tall vertical slivers (`< 1:1`) — WeChat stretches them to 100% width so small menus take over the whole phone screen.
  - **Never** export ultra-flat strips (`> 2.5:1`) — single-line bars become unreadable thin noodles on mobile.
- **3 Framing Tiers (3 档画幅规范)**:
  1. **全景整窗 / 网页首屏 (`4:3` ~ `16:10`, `1440×900~1080`)**: standard `1440×1080` window (`125%` page zoom for web pages); capture the key viewport instead of full-page mega-scrolls.
  2. **局部特写 / 弹窗 / 菜单 (`4:3` ~ `2:1`, `≥ 900px` wide)**: **never crop a small popup/menu tightly by itself** — crop horizontally to include its trigger button and surrounding UI context, keep width `≥ 900px`, and highlight the popup/menu with a red box.
  3. **多步拼图 / 界面对比 (`stitch`)**: omitting `--fixed-width` automatically inherits `1440px` from the active WeChat preset. Use `horizontal2` (`16:9 ~ 2:1`) for 2 local detail crops or `grid2x2` (`4:3`) for 4 micro-steps. **For comparing two full large interfaces, use `vertical2` (or two separate `4:3` images) instead of `horizontal2`** so mobile readers can still read UI text.

## Workflow

Execute these steps in order. Do not skip verification gates.

### 1. Preflight & Project Setup
1. Run `$CLI ping`. It executes directly in standalone headless mode (`mode: "standalone"`) without opening `TutorShot.app`.
2. Check `accessibilityGranted` and `screenRecordingGranted` in the JSON response. If either is `false`, stop and ask the user to grant the missing permission to the **host terminal / Orca app** in System Settings (Privacy & Security) before continuing.
3. Run `$CLI select-project --name "<tutorial-title>"` and `$CLI presets` → `$CLI select-preset --preset "<match>"` (for WeChat articles, use `--preset "公众号"` or `--preset wechat`).

*Done when*: `ping` succeeds with both permissions `true`, and the target tutorial project + preset are active.

### 2. Standardize Target Window Ratio
1. Run `$CLI windows` to verify the exact `appName` and `windowID`.
2. Run `$CLI resize --app "<App>"` to apply the active preset's `windowSize` (e.g., `1440×1080` for the WeChat preset, automatically shrinking proportionally in `4:3` on smaller screens), or pass `--ratio 4:3` / `--width W --height H` to override explicitly. Original window frames are persisted in `cli-state.json` so `--restore` works across commands.

*Done when*: `resize` returns `ok: true` and `actualFrame` confirms the settled window dimensions.

### 3. Capture & Locate UI Controls Precisely
For each tutorial step:
1. Run `$CLI capture --app "<App>" --title "<step-title>"` (pass `--popups` when capturing an open dropdown menu, context menu, or hover tooltip).
2. **Prefer AX coordinates over visual guessing**: run `$CLI inspect-ui --app "<App>" --query "<button-or-label>"` right before or after capture. It returns exact `normalizedRect` (`x,y,width,height` in `[0,1]`) and `center` (`x,y`) for visible controls.
3. Inspect the returned `rawImagePath` directly with your file-reading tool when verifying visual framing, checking for private data to blur, or locating custom non-AX canvas regions.

*Done when*: every planned step has a captured `shotID` and verified coordinates for its callouts.

### 4. Annotate Non-Destructively
Run `$CLI annotate --shot <shotID>` to apply callouts:
- Frame AX button boxes with `--rect x,y,w,h --rect-padding 6` so the red stroke sits cleanly outside button text instead of covering glyphs.
- Place the click indicator with `--cursor-pos cx,cy --cursor-visible true --cursor-shape targetCircle` (default ring + center dot).
- Redact any visible emails, tokens, API keys, or personal paths with `--blur x,y,w,h`.
- For consecutive local sub-steps intended for stitching, apply the **same** `--crop x,y,w,h` across all sub-steps so UI scale and framing align identically.

*Done when*: every shot's annotations and crops are saved (`ok: true`).

### 5. Stitch Related Multi-Step Sub-Flows
When 2–6 consecutive shots illustrate one short interaction sequence (e.g., open menu → toggle switch → save), stitch them instead of stacking large standalone screenshots:
- Run `$CLI stitch --shots <id1,id2,id3> --layout horizontal3 --captions "步骤1|步骤2|步骤3"` (use `grid2x2` for 4 equal steps, `heroLeft2Right` or `heroTop3Bottom` for overview + zoom-ins, `vertical2` for comparing two full large windows, `verticalAuto` for mobile-friendly tall flows).
- Omitting `--fixed-width` automatically inherits the active preset's target width (e.g. `1440` for the WeChat preset).
- Keep `--alignment preserveUIScale` whenever sub-crops differ in width so UI font size stays visually consistent across tiles.

*Done when*: each grouped sub-flow has a `compositeID`.

### 6. Export Manifest, Optional Human Tweak (`tutorshot edit`), & Write Markdown Tutorial
1. Run `$CLI export --out "<images-dir>"` (use `--no-composites` only if composites should be excluded).
2. Visually inspect key exported files from `data.exported[].absolutePath` to confirm clean `1px/2px` borders, zero unwanted transparency, crisp alignment, readable callouts, and (for WeChat) `4:3 ~ 2:1` framing with `1080~1440px` width (`≥ 900px` for local crops).
3. Write the Markdown tutorial referencing the exported images with relative paths, concise action-first step prose, and matching step numbers.
4. Let the user know they can visually fine-tune any red box, arrow, blur, cursor, or WeChat-ratio crop anytime via the built-in zero-dependency local web editor:
   ```bash
   tutorshot edit --project "<tutorial-title>"   # opens http://127.0.0.1:<port>/ in browser (use --no-open to print URL only, Ctrl+C to exit)
   ```
   (Or open `TutorShot.app` offline canvas and press `Cmd+R` to hot-reload.) Restore the target window with `$CLI resize --app "<App>" --restore` if requested.

*Done when*: all referenced image files exist at their Markdown paths and passed visual inspection.
